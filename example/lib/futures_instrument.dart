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

  int get slots => segments.fold(0, (sum, p) => sum + p.$2 - p.$1);

  // SHFE sends a separate quote at both sides of each recess. CFFEX
  // resumes at 13:00 in place of 11:30, so its lunch has just one slot.
  int get quoteSlots => slots + (exchange == 'SHFE' ? segments.length - 1 : 0);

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

  String hours(String Function(String) tr) {
    if (cfd) return tr('新浪财经 CFD 分钟报价 · 按源返回时段显示 · 北京时间');
    if (this == cny) return tr('在岸人民币 · 通常 09:30–次日 03:00 · 北京时间');
    if (forex) return tr('北京时间 06:00–次日 05:59 展示窗口 · 缺报留空');
    final range =
        [for (final (a, b) in segments) '${clock(a)}–${clock(b)}'].join('  ');
    return [tr('北京时间'), range, if (this == treasury) tr('最后交易日仅上午')].join('  ');
  }
}

String clock(int minutes) =>
    '${(minutes ~/ 60 % 24).toString().padLeft(2, "0")}:${(minutes % 60).toString().padLeft(2, "0")}';
