// ignore: implementation_imports
import 'package:stock_chart_flutter/src/exchange_calendar.dart';

typedef FuturesSession = ({int start, int end, List<(int, int)> segments});

// All times below are Beijing wall times. Minutes on the domestic feeds are
// labelled with the END of the interval. Each segment excludes its first minute.
enum Instrument {
  rebar('rb2705', '元/吨', 0, exchange: 'SHFE'),
  shanghaiGold('au2702', '元/克', 2, exchange: 'SHFE'),
  csi300('IF2701', '指数点', 1, exchange: 'CFFEX'),
  treasury('T2703', '百元净价', 3, exchange: 'CFFEX'),
  oil('CL', '美元/桶', 3),
  gold('GC', '美元/盎司', 3),
  copper('CAD', '美元/吨', 3),
  spotGold('XAU', '美元/盎司', 3),
  cny('USDCNY', '在岸人民币/美元', 4, forex: true),
  cnh('USDCNH', '离岸人民币/美元', 5, forex: true),
  euro('EURUSD', '美元/欧元', 5, forex: true);

  const Instrument(this.symbol, this.unit, this.digits,
      {this.exchange, this.forex = false});
  final String symbol, unit;
  final int digits;
  final String? exchange;
  final bool forex;
  bool get domestic => exchange != null;
  bool get cfd => !domestic && !forex;
  int get market => exchange == 'SHFE' ? 113 : 220;

  String format(num? value) => value?.toStringAsFixed(digits) ?? '--';

  // Exchange calendar references
  // https://www.shfe.com.cn/services/calenderandholidays/tradinghours/
  // https://www.cffex.com.cn/hs300/
  // https://www.cffex.com.cn/snjgz/
  List<(int, int)> get segments => switch (this) {
        rebar => const [(1260, 1380), (540, 615), (630, 690), (810, 900)],
        shanghaiGold => const [
            (1260, 1590),
            (540, 615),
            (630, 690),
            (810, 900)
          ],
        csi300 => const [(570, 690), (780, 900)],
        treasury => const [(570, 690), (780, 915)],
        _ => const [],
      };

  int get forexStart => this == cny ? 570 : 360;
  int get forexSpan => this == cny ? 1050 : 1439;

  // Keep the provider's original slots, including a night or afternoon
  // session if it actually sent those quotes. Only change the visible range.
  FuturesSession quoteSession(DateTime first, DateTime last) {
    final day = DateTime.utc(first.year, first.month, first.day);
    var shown = segments;
    var start = 0;
    if (exchange == 'SHFE') {
      // The night before a holiday is cancelled. A normal Monday still
      // includes Friday night's trades. See shfe.com.cn/services/calenderandholidays/holiday/.
      final prior =
          day.subtract(Duration(days: day.weekday == DateTime.monday ? 3 : 1));
      final nightSlots = segments.first.$2 - segments.first.$1 + 1;
      if (slot(first, quote: true) >= nightSlots &&
          exchangeCloseMinute('mainland', prior) == null) {
        shown = segments.sublist(1);
        start = nightSlots;
      }
    } else if (this == treasury && last.hour * 60 + last.minute <= 690) {
      // CFFEX 10-year treasury contract rules, articles 9 and 11. Roll a
      // holiday on the second Friday to the following trading day.
      final month = DateTime.utc(2000 + int.parse(symbol.substring(1, 3)),
          int.parse(symbol.substring(3)));
      var expiry =
          month.add(Duration(days: 7 + (DateTime.friday - month.weekday) % 7));
      while (exchangeCloseMinute('mainland', expiry) == null) {
        expiry = expiry.add(const Duration(days: 1));
      }
      if (day == expiry) shown = segments.sublist(0, 1);
    }
    // SHFE quotes both sides of a break. CFFEX shares a slot at lunch.
    final duration = shown.fold<int>(0, (sum, p) => sum + p.$2 - p.$1);
    final breaks = exchange == 'SHFE' ? shown.length - 1 : 0;
    return (start: start, end: start + duration + breaks, segments: shown);
  }

  int slot(DateTime time, {bool quote = false}) {
    final m = time.hour * 60 + time.minute;
    int offset = 0;
    for (final (start, end) in segments) {
      final current = m < start ? m + 1440 : m;
      if ((current > start || (quote && current == start)) && current <= end) {
        return offset + current - start;
      }
      offset += end - start + (quote && exchange == 'SHFE' ? 1 : 0);
    }
    throw const FormatException('Unexpected trading minute');
  }

  String hours(String Function(String) tr, {FuturesSession? session}) {
    if (cfd) return tr('新浪财经 CFD 分钟报价 · 按源返回时段显示 · 北京时间');
    if (this == cny) return tr('在岸人民币 · 通常 09:30–次日 03:00 · 北京时间');
    if (forex) return tr('北京时间 06:00–次日 05:59 展示窗口 · 缺报留空');
    final range = [
      for (final (a, b) in session?.segments ?? segments)
        '${clock(a)}–${clock(b)}'
    ].join('  ');
    return [tr('北京时间'), range, if (this == treasury) tr('最后交易日仅上午')].join('  ');
  }
}

String clock(int minutes) =>
    '${(minutes ~/ 60 % 24).toString().padLeft(2, "0")}:${(minutes % 60).toString().padLeft(2, "0")}';
