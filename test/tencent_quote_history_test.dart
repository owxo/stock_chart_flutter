import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_quote_history.dart';

void main() {
  test('Quote age uses exchange clock and starts at fifteen seconds', () {
    // Exchange and receipt times from the 21 December Beijing week chart.
    final stamp = DateTime(2026, 12, 21, 9, 39, 34);
    final received = DateTime.utc(2026, 12, 21, 1, 39, 53, 423);
    expect(quoteLagSeconds('bj920368', stamp, received), 19);
    expect(quoteLagSeconds('bj920368', stamp, received.toLocal()), 19);
    expect(
        quoteLagSeconds(
            'bj920368', stamp, DateTime.utc(2026, 12, 21, 1, 39, 48)),
        isNull);
    expect(
        quoteLagSeconds(
            'bj920368', stamp, DateTime.utc(2026, 12, 21, 1, 39, 49)),
        15);
    expect(
        quoteLagSeconds(
            'bj920368', stamp, received.add(const Duration(days: 1))),
        isNull);
  });

  test('Only compare timestamps within the same open market interval', () {
    final stamp = DateTime(2026, 12, 21, 11, 29, 40);
    expect(
        quoteLagSeconds('sz300502', stamp, DateTime.utc(2026, 12, 21, 3, 30)),
        isNull);
    expect(quoteLagSeconds('hk01024', stamp, DateTime.utc(2026, 12, 21, 3, 30)),
        20);
    expect(quoteLagSeconds('sh601899', stamp, DateTime.utc(2026, 12, 21, 5, 1)),
        isNull);
    final afternoon = DateTime(2026, 12, 21, 14, 59, 42);
    final afterClose = DateTime.utc(2026, 12, 21, 7);
    expect(quoteLagSeconds('sh601899', afternoon, afterClose), isNull);
    expect(quoteLagSeconds('sh204007', afternoon, afterClose), 18);
    expect(quoteLagSeconds('hk01024', afternoon, afterClose), 18);
    expect(quoteLagSeconds('hk01024', afternoon, DateTime.utc(2026, 12, 21, 8)),
        isNull);
  });
}
