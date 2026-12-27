/// End of the regular equity session, in minutes after exchange-local midnight.
/// Pass the exchange's calendar date directly, even for a UTC-encoded feed.
/// A closed day has no session. This calendar does not include auctions after
/// continuous trading, extended hours, or special sessions for cash bonds.
///
/// Annual exceptions cover 2024–2027. Outside those years only weekdays and
/// recurring dates apply. Refresh the exceptions from each annual calendar.
int? asianExchangeClose(String market, DateTime date) {
  if (date.weekday > DateTime.friday) return null;
  final year = date.year;
  final day = date.month * 100 + date.day;
  if (day == 101) return null;
  switch (market) {
    case 'mainland':
    case 'beijing':
      if (day == 501 ||
          (day >= 1001 && day <= 1003) ||
          (_mainland[year]?.any((s) => day >= s.$1 && day <= s.$2) ?? false)) {
        return null;
      }
      return 15 * 60;
    case 'hongKong':
      if (const {501, 701, 1001, 1225, 1226}.contains(day) ||
          _hongKong[year]?.contains(day) == true) {
        return null;
      }
      if (day == 1224 || day == 1231 || day == _lunarNewYearsEve[year]) {
        return 12 * 60;
      }
      return 16 * 60;
    case 'japan':
      if (const {102, 103, 211, 429, 503, 504, 505, 1103, 1123, 1231}
              .contains(day) ||
          (year >= 2020 && day == 223) ||
          (year >= 2022 && _japanRecurringHoliday(date, day)) ||
          _japan[year]?.contains(day) == true) {
        return null;
      }
      // TSE extended the afternoon session on 2024-11-05.
      return year * 10000 + day < 20241105 ? 15 * 60 : 15 * 60 + 30;
    case 'korea':
      // KRX closes on the last weekday of the year, including years when
      // December 31 falls on a weekend.
      final lastWeekday =
          day == 1231 || (day >= 1229 && date.weekday == DateTime.friday);
      if (lastWeekday ||
          const {301, 501, 505, 606, 815, 1003, 1009, 1225}.contains(day) ||
          (year >= 2026 && day == 717) ||
          _korea[year]?.contains(day) == true) {
        return null;
      }
      return day == _examDay[year] ? 16 * 60 + 30 : 15 * 60 + 30;
    default:
      throw ArgumentError.value(market, 'market');
  }
}

// Inclusive MMDD ranges in the mainland exchanges' annual notices.
// Compensating weekend workdays are not trading days.
// https://www.sse.com.cn/disclosure/dealinstruc/closed/list/
// https://www.bse.cn/disclosure/Rest_arrangement.html
const _mainland = {
  2024: [
    (209, 217),
    (404, 406),
    (501, 505),
    (610, 610),
    (915, 917),
    (1001, 1007)
  ],
  2025: [(128, 204), (404, 406), (501, 505), (531, 602), (1001, 1008)],
  2026: [
    (101, 103),
    (215, 223),
    (404, 406),
    (501, 505),
    (619, 621),
    (925, 927),
    (1001, 1007)
  ],
  2027: [
    (205, 213),
    (403, 405),
    (501, 505),
    (609, 609),
    (915, 915),
    (1001, 1007)
  ],
};

// Other venues list additional weekday closures as MMDD sets, including
// observed holidays, elections and one-off closures.
// SEHK securities market, independent of Stock Connect availability.
// https://www.hkex.com.hk/News/HKEX-Calendar?sc_lang=en
// https://www.hkex.com.hk/-/media/HKEX-Market/Services/Circulars-and-Notices/Participant-and-Members-Circulars/SEHK/2026/cc_SEHK_CT_077_2026.pdf
// https://www.hkex.com.hk/News/Market-Communications/2024/2409062news?sc_lang=en
const _hongKong = {
  2024: {212, 213, 329, 401, 404, 515, 610, 906, 918, 1011},
  2025: {129, 130, 131, 404, 418, 421, 505, 1007, 1029},
  2026: {217, 218, 219, 403, 406, 407, 525, 619, 1019},
  2027: {208, 209, 326, 329, 405, 513, 609, 916, 1008, 1227},
};
const _lunarNewYearsEve = {2024: 209, 2025: 128, 2026: 216, 2027: 205};

// https://www.jpx.co.jp/english/corporate/about-jpx/calendar/index.html
// https://www8.cao.go.jp/chosei/shukujitsu/gaiyou.html
// https://www.jpx.co.jp/english/corporate/news/news-releases/1030/20230920-01.html
bool _japanRecurringHoliday(DateTime date, int day) {
  if (day == 811) return true;
  // A Sunday in the May 3–5 block moves the holiday to May 6.
  if (day == 506) return date.weekday <= DateTime.wednesday;
  if (date.weekday != DateTime.monday) return false;
  if (const {212, 224, 430, 812, 1104, 1124}.contains(day)) return true;
  // Coming of Age Day and Sports Day are second Mondays. Marine Day and
  // Respect for the Aged Day fall on the third Monday.
  return switch (date.month) {
    1 || 10 => date.day >= 8 && date.day <= 14,
    7 || 9 => date.day >= 15 && date.day <= 21,
    _ => false,
  };
}

// Equinoxes, their observed days, and any intervening national holiday.
const _japan = {
  2024: {320, 923},
  2025: {320, 923},
  2026: {320, 922, 923},
  2027: {322, 923},
};

// https://open.krx.co.kr/contents/MKD/01/0110/01100305/MKD01100305.jsp
// KRX exam-day notices shift both open and close one hour later.
// https://kind.krx.co.kr/external/2026/11/05/000141/20261105000216/99303.htm
const _korea = {
  2024: {209, 212, 410, 506, 515, 916, 917, 918, 1001},
  2025: {127, 128, 129, 130, 303, 506, 603, 1006, 1007, 1008},
  2026: {216, 217, 218, 302, 525, 603, 817, 924, 925, 1005},
  2027: {208, 209, 503, 513, 719, 816, 914, 915, 916, 1004, 1011, 1227},
};
const _examDay = {2024: 1114, 2025: 1113, 2026: 1119};
