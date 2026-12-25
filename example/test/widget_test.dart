import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';

import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/main.dart';

void main() {
  testWidgets('Embedded example starts at the period tabs', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const ExampleApp(embedded: true, initialSymbol: ''),
    );

    final chart = find.byType(TencentStockChartPage);
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('市场'), findsNothing);
    expect(tester.getRect(chart), const Rect.fromLTWH(0, 0, 390, 517));
    await tester.tap(find.text('日K'));
    await tester.pumpAndSettle();
    expect(tester.getRect(chart), const Rect.fromLTWH(0, 0, 390, 561));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Example app renders timeframe tabs',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const ExampleApp());

    expect(find.text('分时'), findsWidgets);
    expect(find.text('五日'), findsOneWidget);
    expect(find.text('日K'), findsWidgets);
    expect(find.text('周K'), findsWidgets);
    expect(find.text('月K'), findsWidgets);
    expect(find.text('市场'), findsOneWidget);
    expect(find.text('股票代码'), findsOneWidget);
    expect(find.text('卖5'), findsNothing);
    expect(find.text('买1'), findsNothing);
    expect(find.text('腾讯数据加载失败，暂无可展示行情'), findsNothing);

    await tester.tap(find.text('五日'));
    await tester.pumpAndSettle();

    expect(find.text('五日'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Market examples scroll on narrow screens without loading quotes',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ExampleApp(initialSymbol: ''));
    await tester.enterText(find.byType(EditableText), 'usAA');
    await tester.tap(find.text('市场'));
    await tester.pumpAndSettle();
    for (final code in [
      'sh600519',
      'sz000001',
      'bj920982',
      'hk00700',
      'hkHSI',
      'hkHSTECH',
      'hkHSCEI',
      'hkHSCCI',
      'hkHSF',
      'hkHSU',
      'hkHSP',
      'hkHSC',
      'hkVHSI',
      'usAAPL.OQ',
      'usKO.N',
      'usNBI',
      'ukHSBA',
      'ukBP.',
      'ukRR.',
      'ukUKX',
      'ukMCX',
      'ukAXX',
      'jp7203',
      'kr005930',
    ]) {
      expect(find.text(code), findsOneWidget);
      expect(TencentStockChartPage.normalizeSymbol(code), code);
    }
    await tester.ensureVisible(find.text('hkVHSI'));
    await tester.pumpAndSettle();
    expect(find.text('恒指波动率指数').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('usNBI'));
    await tester.pumpAndSettle();
    expect(find.text('纳斯达克生物科技').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('kr005930'));
    await tester.pumpAndSettle();
    expect(find.text('韩股').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('usAA'), findsOneWidget);
    expect(
        tester
            .widget<TencentStockChartPage>(find.byType(TencentStockChartPage))
            .symbol,
        isEmpty);
    await tester.tap(find.byTooltip('清空代码'));
    await tester.pumpAndSettle();
    expect(find.text('usAA'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Submitting and clearing an invalid code updates form feedback',
      (WidgetTester tester) async {
    await tester.pumpWidget(const ExampleApp(initialSymbol: ''));

    await tester.enterText(find.byType(EditableText), 'abc');
    await tester.tap(find.byTooltip('加载行情'));
    await tester.pumpAndSettle();

    expect(find.text('请输入有效代码，如 600519 或 hk00700'), findsOneWidget);
    expect(
        tester
            .widget<TencentStockChartPage>(find.byType(TencentStockChartPage))
            .symbol,
        isEmpty);

    await tester.tap(find.byTooltip('清空代码'));
    await tester.pumpAndSettle();

    expect(find.text('abc'), findsNothing);
    expect(find.text('请输入有效代码，如 600519 或 hk00700'), findsNothing);
  });

  testWidgets('Validates an invalid initial code', (WidgetTester tester) async {
    await tester.pumpWidget(const ExampleApp(initialSymbol: 'abc'));

    expect(find.text('abc'), findsOneWidget);
    expect(find.text('请输入有效代码，如 600519 或 hk00700'), findsOneWidget);
    expect(
        tester
            .widget<TencentStockChartPage>(find.byType(TencentStockChartPage))
            .symbol,
        isEmpty);
  });

  testWidgets('Editing a rejected code clears its error without submitting',
      (tester) async {
    await tester.pumpWidget(const ExampleApp(initialSymbol: '123'));
    final error = find.text('请输入有效代码，如 600519 或 hk00700');
    expect(error, findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'sh600050');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(
        tester
            .widget<TencentStockChartPage>(find.byType(TencentStockChartPage))
            .symbol,
        isEmpty);
    await tester.enterText(find.byType(EditableText), '123');
    await tester.tap(find.byTooltip('加载行情'));
    await tester.pumpAndSettle();
    expect(error, findsOneWidget);
    await tester.tap(find.byTooltip('清空代码'));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });
}
