import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/futures_comparison.dart';
import 'package:stock_chart_flutter_example/futures_instrument.dart';
import 'package:stock_chart_flutter_example/phone_comparison.dart';

void main() {
  testWidgets(
      'Picker loads every supported contract, CFD and FX pair before returning to stocks',
      (tester) async {
    await tester.pumpWidget(const PhoneComparisonApp());
    await tester.pumpAndSettle();
    for (final code in [
      for (final market in Instrument.values) market.symbol,
      'sz000001'
    ]) {
      await tester.tap(find.text('切换品种'));
      await tester.pumpAndSettle();
      final choice = find.descendant(
          of: find.byType(BottomSheet), matching: find.text(code));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(find.byType(FuturesComparison),
          code != 'sz000001' ? findsOneWidget : findsNothing);
      if (code != 'sz000001') {
        expect(
            tester
                .widget<FuturesComparison>(find.byType(FuturesComparison))
                .symbol,
            code);
        expect(find.text('分时'), findsOneWidget);
      }
      expect(find.byType(TencentStockChartPage),
          code != 'sz000001' ? findsNothing : findsOneWidget);
    }
  });
}
