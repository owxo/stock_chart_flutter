part of 'tencent_stock_chart_page.dart';

extension _PeriodMenu on _TencentStockChartPageState {
  Widget _morePeriods() {
    final period = _minutePeriod;
    final active = _visibleFeed;
    final time = period != null
        ? null
        : _TencentStockChartPageState._periodCounts.containsKey(active)
            ? _candles(active).lastOrNull?.time
            : (active == _Feed.minute ? _visibleIntraday : _visibleFiveDay)
                .lastOrNull
                ?.time;
    final intraday = active == _Feed.minute || active == _Feed.fiveDay;
    return SizedBox(
      height: 34,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        scrollDirection: Axis.horizontal,
        children: [
          for (final minutes in const [120, 60, 30, 15, 5, 1])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Semantics(
                selected: period == minutes,
                button: true,
                child: InkWell(
                  onTap: () => _updateControls(() {
                    _minutePeriod = minutes;
                    _intradayFocusIndex = _fiveDayFocusIndex = null;
                  }),
                  child: Container(
                    alignment: Alignment.center,
                    width: 51,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: period == minutes
                          ? const Color(0xffececec)
                          : Colors.white,
                      border:
                          Border.all(color: const Color(0xffd6d6d6), width: .7),
                    ),
                    child: Text(_tr('{0}分', [minutes]),
                        style: TextStyle(
                            fontSize: 13,
                            color:
                                period == minutes ? _marketInk : _marketLabel,
                            fontWeight: period == minutes
                                ? FontWeight.w600
                                : FontWeight.normal)),
                  ),
                ),
              ),
            ),
          TextButton(
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                foregroundColor: _marketLabel,
                textStyle: const TextStyle(fontSize: 12)),
            onPressed: () {
              if (period != null) {
                _updateControls(() => _minuteRefresh++);
              } else if (_TencentStockChartPageState._periodCounts
                  .containsKey(active)) {
                _loadCandles(active);
              } else {
                _refreshIntradayOnly();
              }
            },
            child: Text(_tr('刷新行情')),
          ),
          if (time != null)
            Center(
                child: Text(
                    _tr(intraday ? '  分时截至{0}' : '  交易日期 {0}', [
                      time
                          .toIso8601String()
                          .substring(0, intraday ? 19 : 10)
                          .replaceFirst('T', ' ')
                    ]),
                    style: const TextStyle(fontSize: 12, color: _marketLabel))),
        ],
      ),
    );
  }
}

// A keyed minute chart owns its own polling cycle. Switching intervals
// disposes the old state so its pending response cannot overwrite the new one.
class _MinuteKChart extends StatefulWidget {
  const _MinuteKChart(
      {required super.key,
      required this.locale,
      required this.minutes,
      required this.symbol,
      required this.showVolume,
      required this.volumeUnit,
      required this.refresh,
      required this.interval});
  final Locale? locale;
  final int minutes;
  final String symbol;
  final bool showVolume;
  final String volumeUnit;
  final int refresh;
  final int interval;
  @override
  State<_MinuteKChart> createState() => _MinuteKChartState();
}

class _MinuteKChartState extends State<_MinuteKChart> {
  Timer? _timer;
  bool _busy = false;
  bool _failed = false;
  List<TencentCandle> _series = const [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_MinuteKChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refresh != widget.refresh ||
        oldWidget.interval != widget.interval) {
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    _timer?.cancel();
    _busy = true;
    try {
      final data = await fetchTencentMinuteCandles(widget.symbol,
          minutes: widget.minutes);
      if (!mounted) return;
      final previous = _series.lastOrNull;
      final latest = data.lastOrNull;
      if (previous != null &&
          (latest == null ||
              latest.time.isBefore(previous.time) ||
              (previous.quoteTime != null &&
                  (latest.quoteTime == null
                      ? latest.time == previous.time
                      : latest.quoteTime!.isBefore(previous.quoteTime!))))) {
        _failed = true;
      } else {
        _series = data;
        _failed = false;
      }
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (widget.interval > 0) {
          _timer = Timer(Duration(seconds: max(15, widget.interval)), _load);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = ChartStrings.of(widget.locale);
    if (_series.isEmpty) {
      return Center(
          child: _busy
              ? const CircularProgressIndicator()
              : TextButton(
                  onPressed: () {
                    _load();
                    setState(() {});
                  },
                  child:
                      Text(tr(_failed ? '分钟 K 加载失败，点按重试' : '暂无该周期数据，点按重试'))));
    }
    final (dif, dea) = _calculateMacdLines(_series, const {}, true);
    final stamp = _series.last.quoteTime;
    return Column(children: [
      if (_failed || stamp != null)
        SizedBox(
          height: 20,
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                  [
                    if (_failed) tr('刷新失败，保留上次行情'),
                    if (stamp != null)
                      tr('报价 {0}', [
                        stamp
                            .toIso8601String()
                            .substring(0, 19)
                            .replaceFirst('T', ' ')
                      ]),
                    tr('横轴为区间结束时间'),
                  ].join(' · '),
                  style: TextStyle(
                      fontSize: 11,
                      color: _failed ? Colors.orange.shade900 : _marketLabel))),
        ),
      Expanded(
          child: CandlestickChartWithPanes(
        embedded: true,
        locale: widget.locale,
        periodLabel: tr('{0}分钟', [widget.minutes]),
        minutePeriod: widget.minutes,
        priceBasis: '未复权',
        zeroIsMissing: true,
        showVolume: widget.showVolume,
        priceDecimals: tencentPriceDecimals(widget.symbol),
        candleDecimals: [for (final item in _series) item.priceDecimals],
        closeDecimals: [for (final item in _series) item.closeDecimals],
        volumeUnit: widget.volumeUnit,
        data: _series,
        theme: _TencentStockChartPageState._embeddedTheme,
        firstIndicator: dif,
        secondIndicator: dea,
        indicatorLabel: 'MACD 12/26/9 · DIF / DEA',
      ))
    ]);
  }
}
