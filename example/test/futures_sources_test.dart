import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter_example/futures_data.dart';
import 'package:stock_chart_flutter_example/futures_instrument.dart';

// These are opt-in contract checks. Regular widget tests use only recorded
// structures and MockClient. Never depend on market availability on CI.
void main() {
  test('All source codes identify a unique instrument', () {
    expect(Instrument.values.map((i) => i.symbol).toSet(),
        hasLength(Instrument.values.length));
  });
  if (!const bool.fromEnvironment('CHECK_QUOTE_SOURCES')) return;
  for (final instrument in Instrument.values) {
    test('Public market responses for ${instrument.symbol}', () async {
      final feed = MarketFeed(instrument);
      addTearDown(feed.close);
      if (instrument.domestic) {
        final quote = await feed.snapshot();
        expect(quote.instrument, instrument);
      }
      final points = await feed.intraday();
      expect(points, isNotEmpty);
      final days = await feed.history(0);
      expect(days.bars, isNotEmpty);
      for (final monthly in [true, false]) {
        expect(days.aggregate(monthly: monthly).bars, isNotEmpty);
      }
      if (!instrument.cfd) {
        for (final period in [if (instrument.domestic) 1, 5, 15, 30, 60]) {
          expect((await feed.history(period)).bars, isNotEmpty);
        }
      }
    });
  }
}
