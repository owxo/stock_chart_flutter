import 'asian_exchange_dates.dart';
import 'western_exchange_dates.dart';

/// Exchange-local close of the regular equity session. A holiday has no close.
/// Use exchange calendar fields as supplied by the feed, not the device zone.
int? exchangeCloseMinute(String market, DateTime date) =>
    market == 'us' || market == 'uk'
        ? westernExchangeClose(market, date)
        : asianExchangeClose(market, date);

/// Latest completed regular session, using UTC fields as a wall-clock date.
/// A Sunday in Asia and a Friday night in New York need not be the same date.
DateTime lastCompletedSession(String market, DateTime instant) {
  final local = switch (market) {
    'us' || 'uk' => westernExchangeTime(market, instant),
    'japan' || 'korea' => instant.toUtc().add(const Duration(hours: 9)),
    _ => instant.toUtc().add(const Duration(hours: 8)),
  };
  var date = DateTime.utc(local.year, local.month, local.day);
  final close = exchangeCloseMinute(market, date);
  if (close != null && local.hour * 60 + local.minute >= close) return date;
  do {
    date = date.subtract(const Duration(days: 1));
  } while (exchangeCloseMinute(market, date) == null);
  return date;
}
