// Regular equity sessions, checked against the 2024–2028 exchange calendars.
// Recurring rules extend beyond those years. Add unscheduled closures here
// when announced. Overnight sessions and closing auctions have separate clocks.
// https://www.nyse.com/trade/hours-calendars
// https://www.nasdaq.com/market-activity/stock-market-holiday-schedule
// https://www.londonstockexchange.com/en/resources/markets-products/business-days
// https://www.gov.uk/bank-holidays

/// Closing minute of the exchange-local [date], or null on a non-trading day.
/// The supplied calendar fields already belong to the exchange's time zone.
int? westernExchangeClose(String market, DateTime date) {
  if (date.weekday > DateTime.friday) return null;
  if (date.month == 3 || date.month == 4) {
    final offset = DateTime.utc(date.year, date.month, date.day)
        .difference(_easterSunday(date.year))
        .inDays;
    if (offset == -2 || (market == 'uk' && offset == 1)) return null;
  }
  return switch (market) {
    'us' => _newYorkClose(date),
    'uk' => _londonClose(date),
    _ => throw ArgumentError.value(market, 'market'),
  };
}

int? _newYorkClose(DateTime date) {
  final year = date.year, month = date.month, day = date.day;
  final monday = date.weekday == DateTime.monday;
  final friday = date.weekday == DateTime.friday;
  final stamp = year * 10000 + month * 100 + day;
  // Hurricane Sandy and national days of mourning for Bush and Carter.
  if (const {20121029, 20121030, 20181205, 20250109}.contains(stamp)) {
    return null;
  }
  // A Saturday New Year does not close the last Friday of the prior year.
  if (month == 1 && (day == 1 || (monday && day == 2))) return null;
  if (monday &&
      ((month == 1 && year >= 1998 && day >= 15 && day <= 21) ||
          (month == 2 && day >= 15 && day <= 21) ||
          (month == 5 && day >= 25) ||
          (month == 9 && day <= 7))) {
    return null;
  }
  bool observed(int holiday) =>
      day == holiday ||
      (friday && day == holiday - 1) ||
      (monday && day == holiday + 1);
  if ((month == 6 && year >= 2022 && observed(19)) ||
      (month == 7 && observed(4)) ||
      (month == 12 && observed(25))) {
    return null;
  }
  // Thanksgiving is the fourth Thursday, followed by a short Friday.
  if (month == 11) {
    if (date.weekday == DateTime.thursday && day >= 22 && day <= 28) {
      return null;
    }
    if (friday && day >= 23 && day <= 29) return 13 * 60;
  }
  if ((month == 7 && day == 3) || (month == 12 && day == 24)) return 13 * 60;
  return 16 * 60;
}

int? _londonClose(DateTime date) {
  final year = date.year, month = date.month, day = date.day;
  final monday = date.weekday == DateTime.monday;
  // Moved holidays, jubilees, the state funeral and the coronation.
  const exceptional = {
    20110429,
    20120604,
    20120605,
    20200508,
    20220602,
    20220603,
    20220919,
    20230508,
  };
  if (exceptional.contains(year * 10000 + month * 100 + day)) return null;
  if (month == 1 && (day == 1 || (monday && day <= 3))) return null;
  if (month == 5 && monday) {
    if (day <= 7 && year != 2020) return null;
    if (day >= 25 && year != 2012 && year != 2022) return null;
  }
  if (month == 8 && monday && day >= 25) return null;
  if (month == 12) {
    // Christmas and Boxing Day move to separate weekdays after the weekend.
    if (day == 25 ||
        day == 26 ||
        ((day == 27 || day == 28) && date.weekday <= DateTime.tuesday)) {
      return null;
    }
    // The final trading days before Christmas and New Year can be Fridays.
    if (day == 24 ||
        day == 31 ||
        (date.weekday == DateTime.friday &&
            const {22, 23, 29, 30}.contains(day))) {
      return 12 * 60 + 30;
    }
  }
  return 16 * 60 + 30;
}

// Meeus/Jones/Butcher Gregorian computus for Good Friday and Easter Monday.
DateTime _easterSunday(int year) {
  final a = year % 19, b = year ~/ 100, c = year % 100;
  final f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - b ~/ 4 - g + 15) % 30;
  final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final base = h + l - 7 * m + 114;
  return DateTime.utc(year, base ~/ 31, base % 31 + 1);
}

/// Read [instant] in the exchange's wall clock. UTC fields carry the local
/// readings so device daylight-saving rules cannot shift the date or hour.
/// Uses modern US (since 2007) and UK clock rules.
/// https://www.nist.gov/pml/time-and-frequency-division/popular-links/daylight-saving-time-dst
/// https://www.gov.uk/when-do-the-clocks-change
DateTime westernExchangeTime(String market, DateTime instant) {
  final utc = instant.toUtc();
  final year = utc.year;
  DateTime lastSunday(int month) {
    final end = DateTime.utc(year, month + 1, 0, 1);
    return end.subtract(Duration(days: end.weekday % 7));
  }

  DateTime sundayFrom(int month, int day, int hour) {
    final first = DateTime.utc(year, month, day, hour);
    return first.add(Duration(days: (DateTime.sunday - first.weekday) % 7));
  }

  // Both UK transitions are at 01:00 UTC. New York changes at 02:00 local,
  // first in standard time (UTC-5), then in daylight time (UTC-4).
  final (start, end, standard) = switch (market) {
    'us' => (sundayFrom(3, 8, 7), sundayFrom(11, 1, 6), -5),
    'uk' => (lastSunday(3), lastSunday(10), 0),
    _ => throw ArgumentError.value(market, 'market'),
  };
  final summer = !utc.isBefore(start) && utc.isBefore(end);
  return utc.add(Duration(hours: standard + (summer ? 1 : 0)));
}
