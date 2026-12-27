import 'dart:async';
import 'dart:math' show max, min, pi, pow;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'chart_strings.dart';
import 'exchange_calendar.dart';
import 'tencent_regular_session.dart';
import 'hong_kong_depth.dart';
import 'models/candle_data.dart';
import 'models/line_point.dart';
import 'stock_candlestick_chart.dart';
import 'stock_chart_theme.dart';
import 'stock_quote_header.dart';
import 'quote_fundamentals.dart';
import 'tencent_candle_quote_time.dart';
import 'tencent_quote_data_source.dart';
import 'tencent_quote_history.dart';
import 'tencent_live_quote.dart';
import 'tencent_intraday_scale.dart';
import 'tencent_five_minute.dart';
import 'tencent_minute_candles.dart';

part 'tencent_embedded_periods.dart';

part 'tencent_stock_chart_painters.dart';
part 'tencent_stock_chart_right_panel.dart';
part 'tencent_embedded_market_panel.dart';
part 'tencent_embedded_trade_stats.dart';
part 'tencent_embedded_trade_tape.dart';
part 'tencent_embedded_sessions.dart';
part 'tencent_intraday_macd.dart';
part 'tencent_intraday_studies.dart';
part 'tencent_embedded_wide.dart';
part 'tencent_embedded_chart_controls.dart';
part 'tencent_five_day_reference.dart';
part 'tencent_quote_summary.dart';
part 'tencent_quote_header.dart';
part 'tencent_quote_details.dart';
part 'tencent_candle_events.dart';
part 'tencent_session_notices.dart';
part 'tencent_uk_prices.dart';

const _intradayTotalSlots = 240;

enum _Feed { minute, day, week, month, fiveDay, trades, snapshot }

enum _TimeAxisMode { intraday, multiDay }

class TencentStockChartPage extends StatefulWidget {
  const TencentStockChartPage({
    super.key,
    this.symbol = '',
    this.locale,
    this.autoRefreshSeconds = 3,
    this.refreshToken = 0,
    this.onSymbolLoaded,
    this.showQuoteHeader = false,
    this.loadQuoteFundamentals,
    this.hongKongDepth,
  })  : _embedded = false,
        height = null,
        onExtendedHours = null,
        supplementBeijingAverage = false,
        postSessionInset = 0,
        referenceHeights = null;

  /// Period tabs and charts with an optional quote header, suitable for a column or scrolling page.
  ///
  /// At 390 logical pixels wide, the preferred heights are 517 for intraday,
  /// 445 for five days and 561 for candles. Set [height] to keep the same size
  /// across periods. As usual, the parent's constraints take precedence.
  const TencentStockChartPage.embedded({
    super.key,
    this.symbol = '',
    this.locale,
    this.autoRefreshSeconds = 3,
    this.refreshToken = 0,
    this.onSymbolLoaded,
    this.showQuoteHeader = false,
    this.loadQuoteFundamentals,
    this.hongKongDepth,
    this.height,
    this.onExtendedHours,
    this.referenceHeights,
    this.postSessionInset = 0,
    this.supplementBeijingAverage = false,
  })  : assert(height == null || (height > 0 && height < double.infinity)),
        assert(postSessionInset >= 0 && postSessionInset < double.infinity),
        _embedded = true;

  final bool _embedded;

  /// Language for this chart's built-in labels, menus and messages.
  ///
  /// Defaults to Simplified Chinese regardless of the app locale.
  /// Use zh-Hant, zh-TW, zh-HK or zh-MO for Traditional Chinese. Also
  /// supports en, ja, ko, es, pt, it, fr, de, nl, ru, id, ms, vi, th, ar,
  /// hi, tr, pl, he, sv, da, nb, fi, cs and el, including regional variants.
  /// Norwegian (no) uses Bokmål (nb). Other languages use Simplified Chinese.
  /// Updating this property keeps the current symbol, data and period.
  final Locale? locale;

  /// Show the current quote above the period tabs. Tap it for more fields.
  /// Adds [StockQuoteHeader.heightWithSeparator] to the preferred height.
  /// Disabled by default. Does not affect the separate fullscreen controls.
  final bool showQuoteHeader;

  /// Optional supplemental figures for the expanded mainland quote.
  /// No extra requests are made by the chart without a loader.
  final QuoteFundamentalsLoader? loadQuoteFundamentals;

  /// Fixed chart height including the tabs, excluding the optional header.
  final double? height;

  /// Preferred heights at a reference width of 390 logical pixels. The host
  /// may reserve different space for a quote header in each chart mode.
  /// Positive, finite values scale with width. [height] overrides all three.
  final ({double intraday, double fiveDay, double candles})? referenceHeights;

  /// Extra space used by the host's post-close quote row at a width of
  /// 390. Applied only when extended minutes exist, except on five days.
  /// A fixed [height] takes precedence.
  final double postSessionInset;

  /// Allow a separate Eastmoney request for missing Beijing minute averages.
  /// Other markets and the original Tencent prices remain unaffected.
  final bool supplementBeijingAverage;

  final String symbol;

  /// Optional provider snapshot for the embedded Hong Kong order book.
  /// Snapshots for other symbols are ignored.
  final HongKongDepth? hongKongDepth;

  /// Open the host's independent US extended-hours chart from the session menu.
  final VoidCallback? onExtendedHours;
  final int autoRefreshSeconds;

  /// Change this value to retry the current symbol without leaving its tab.
  final int refreshToken;

  /// Called once per symbol selection when the first usable quote or history
  /// arrives. Receives the normalized input code, including short US tickers.
  final ValueChanged<String>? onSymbolLoaded;

  /// Normalizes a Tencent ticker. A short US ticker is resolved at load time.
  static String normalizeSymbol(String input) => normalizeTencentSymbol(input);

  @override
  State<TencentStockChartPage> createState() => _TencentStockChartPageState();
}

class _TencentStockChartPageState extends State<TencentStockChartPage>
    with TickerProviderStateMixin {
  ChartStrings get _tr => ChartStrings.of(widget.locale);

  static const _chartTabs = [
    (feed: _Feed.minute, label: '分时'),
    (feed: _Feed.day, label: '日K'),
    (feed: _Feed.week, label: '周K'),
    (feed: _Feed.month, label: '月K'),
    (feed: _Feed.fiveDay, label: '五日'),
  ];
  static const _chartTheme = StockChartTheme(
    backgroundColor: Color(0xFFFFFFFF),
    gridColor: Color(0xFFE6EBF2),
    textColor: Color(0xFF6B7785),
    bullColor: Color(0xFFE53935),
    bearColor: Color(0xFF10B981),
    crosshairColor: Color(0x668AA0B8),
    lineColor: Color(0xFF1F6FFF),
    maColors: [
      Color(0xFFF4B400),
      Color(0xFF1F6FFF),
      Color(0xFF8B5CF6),
      Color(0xFF008C82),
    ],
  );

  static const _embeddedTheme = StockChartTheme(
    backgroundColor: Colors.white,
    gridColor: Color(0xFFE8E8E8),
    textColor: _marketLabel,
    bullColor: Color(0xFFC70100),
    bearColor: Color(0xFF016701),
    crosshairColor: Color(0xFF666666),
    lineColor: Colors.black,
    maColors: [
      Color(0xFF505050),
      Color(0xFF9901FD),
      Color(0xFFFCB00A),
      Color(0xFF08089B),
    ],
  );

  final _hiddenOptions = {_ChartOption.quoteTime, _ChartOption.afterHours};

  final _surfaceKey = GlobalKey();
  final _wide = OverlayPortalController();
  bool _wideListVisible = true;
  LocalHistoryEntry? _expandedEntry;
  void _openWide() {
    final route = ModalRoute.of(context);
    if (_wide.isShowing || route == null) return;
    _expandedEntry = LocalHistoryEntry(onRemove: () {
      if (_expandedEntry == null) return;
      _expandedEntry = null;
      if (mounted && _wide.isShowing) {
        _wide.hide();
        setState(() {});
      }
    });
    route.addLocalHistoryEntry(_expandedEntry!);
    _periodsOpen = false;
    _wide.show();
    setState(() {});
  }

  void _closeWide() => _expandedEntry?.remove();

  void _toggleChartOption(_ChartOption option) {
    if (option == _ChartOption.fullscreen) {
      _openWide();
      return;
    }
    setState(() {
      _fiveDayFocusIndex = null;
      _intradayFocusIndex = null;
      if (!_hiddenOptions.remove(option)) _hiddenOptions.add(option);
    });
  }

  bool _enabled(_ChartOption option) =>
      !_embedded || !_hiddenOptions.contains(option);

  late TabController _tabController;
  late List<({_Feed feed, String label})> _tabs;
  late String _symbol;
  late TencentMarket _market;
  TencentSnapshot? _snapshot;
  TencentExtendedQuote? _extendedQuote;
  final _ukQuoteUnits = <String>{};
  final _otherUkPrices = <_Feed, double>{};
  ({double low, double high})? _conflictingVolumes;
  TencentSymbolIssue? _symbolIssue;
  Map<_Feed, _CandleEvents> _candleEvents = const {};
  final _olderSplits = _OlderSplits();
  bool _overviewOpen = false;
  bool _quoteDetailsOpen = false;
  bool get _embedded => widget._embedded;
  bool _refreshAllOnClose = false;

  void _toggleOverview() {
    setState(() {
      _overviewOpen = !_overviewOpen;
      if (_overviewOpen) {
        _intradayFocusIndex = null;
        _fiveDayFocusIndex = null;
      } else if (_refreshAllOnClose) {
        _refreshCandles();
      } else {
        _refreshVisibleCandles();
      }
    });
  }

  _Feed get _visibleFeed => _overviewOpen
      ? (_market == TencentMarket.uk ? _Feed.snapshot : _Feed.minute)
      : _tabs[_tabController.index].feed;

  void _configureTabs([int previous = 0]) {
    // Preserve explicit provider codes supplied by existing callers.
    final normalized = normalizeTencentSymbol(widget.symbol);
    _symbol = normalized.isEmpty ? widget.symbol.trim() : normalized;
    _market = TencentMarket.of(_symbol);
    _tabs = !_market.hasHistory
        ? const [(feed: _Feed.snapshot, label: '行情')]
        : _market.hasFiveDay
            ? _chartTabs
            : _chartTabs.take(4).toList();
    _tabController = TabController(
        length: _tabs.length,
        vsync: this,
        initialIndex: previous < _tabs.length ? previous : 0);
    _tabController.addListener(_handleTabChanged);
  }

  bool get _minutePanelMarket =>
      _isUkStock || (_market == TencentMarket.hongKong && !_isHkIndex);

  bool get _showRightPanel {
    if (_embedded && _minutePanelMarket) {
      if (_market == TencentMarket.hongKong &&
          widget.hongKongDepth?.symbol == _symbol) {
        return true;
      }
      final book = _orderBook;
      return (book != null &&
              _belongsToSession(book.quoteTime, _session) &&
              (book.buys.isNotEmpty || book.sells.isNotEmpty)) ||
          _visibleIntraday
              .whereType<TencentMinutePoint>()
              .any((p) => p.hasPrice);
    }
    if (!_market.hasTrades || isTencentUsIndex(_symbol)) return false;
    // Some indices publish prints despite having no depth. Do not treat
    // an empty book, a pending request or a network error as proof of absence.
    if (!isTencentMainlandIndex(_symbol)) return true;
    if (_embedded) return false;
    final book = _orderBook;
    return book == null ||
        book.buys.isNotEmpty ||
        book.sells.isNotEmpty ||
        _currentTrades != null ||
        _intradayDetailsExpanded ||
        !_completed.contains(_Feed.trades) ||
        _failed.contains(_Feed.trades);
  }

  late final TencentQuoteDataSource _quoteDataSource;
  final _tradeDetailsScroll = ScrollController(keepScrollOffset: false);
  Timer? _intradayRefreshTimer;
  // Each period has its own freshness window, including while off screen.
  final _candleTimers = <_Feed, ({Timer timer, DateTime due})>{};
  final _quoteHistory = TencentQuoteHistory();
  // Keep the source message until build so cached warnings follow the locale.
  final _candleWarnings = <_Feed, ChartMessage>{};
  final _rechecked = <_Feed>{};
  Timer? _recheckTimer;

  bool get _domesticOrHongKong =>
      _market == TencentMarket.mainland ||
      _market == TencentMarket.beijing ||
      _market == TencentMarket.hongKong;
  int _requestGeneration = 0;
  bool _reportedSymbol = false;
  int _candleGeneration = 0;
  static const _periodCounts = {
    _Feed.day: 320,
    _Feed.week: 160,
    _Feed.month: 120
  };
  DateTime? _session;
  bool _refreshOnFirstMinute = false;
  final _pending = <_Feed>{};
  final _slowTimers = <_Feed, Timer>{};
  final _completed = <_Feed>{};
  final _failed = <_Feed>{};

  List<CandleData> _dayCandles = const [];
  List<CandleData> _weekCandles = const [];
  List<CandleData> _monthCandles = const [];
  List<LinePoint> _intradayLine = const [];
  List<LinePoint>? _regularMinutes;
  // Keep the original averages so either feed can arrive or be corrected first.
  List<LinePoint> _fiveDaySource = const [];
  List<LinePoint> _fiveDayLine = const [];
  List<LinePoint> _fiveMinuteLine = const [];

  bool get _canGroupMinutes =>
      _embedded &&
      (_market == TencentMarket.beijing ||
          (_market == TencentMarket.mainland &&
              (_symbol.startsWith('sh6') ||
                  _symbol.startsWith('sz0') ||
                  _symbol.startsWith('sz3'))));

  bool get _groupMinutes =>
      _canGroupMinutes &&
      _enabled(_ChartOption.groupMinutes) &&
      _fiveMinuteLine.isNotEmpty;

  List<LinePoint> get _visibleFiveDay =>
      _groupMinutes ? _fiveMinuteLine : _fiveDayLine;

  void _updateFiveDayLine() {
    final checked =
        regularEquityMinutes(_checkedFiveDayLine(), _market, _snapshot);
    if (identical(checked, _fiveDayLine)) return;
    _fiveDayLine = checked;
    _fiveMinuteLine = _canGroupMinutes ? fiveMinuteSeries(checked) : const [];
  }

  // UK prices and listing status arrive on independent feeds. A perfectly
  // flat, zero-volume session is ambiguous until its snapshot arrives.
  List<LinePoint> get _visibleIntraday {
    if (_isUkStock &&
        (_snapshot == null || _referenceLabel(_snapshot) != null) &&
        _intradayLine.isNotEmpty &&
        _intradayLine.every((p) =>
            p is TencentMinutePoint &&
            p.value == _intradayLine.first.value &&
            p.cumulativeVolume == 0)) {
      return const [];
    }
    if (_regularMinutes != null &&
        (!_embedded || !_enabled(_ChartOption.afterHours))) {
      return _regularMinutes!;
    }
    return _intradayLine;
  }

  TencentOrderBook? _orderBook;
  TencentTradeBatch? _tradeBatch;
  TencentTradeBatch? _tradeDetailsBatch;
  int _tradeDetailsRevision = 0;
  double _tradeReadingOffset = 0;
  bool _intradayDetailsExpanded = false;
  bool _isLoadingTradeDetails = false;
  bool _awaitingFirstPage = false;
  bool _tradeDetailsLoadFailed = false;
  int? _intradayFocusIndex;
  int? _fiveDayFocusIndex;
  Offset? _touchRelease;
  double? _focusY;
  Timer? _lineDismiss;
  int _intradayRightTab = 0;
  int? _minutePeriod;
  bool _periodsOpen = false;
  int _minuteRefresh = 0;
  _MinuteStudy _firstStudy = _MinuteStudy.volume;
  bool _twoStudies = false;

  void _updateControls(VoidCallback change) => setState(change);
  void _setMinuteStudies(_MinuteStudy first, bool two) {
    setState(() {
      _firstStudy = first;
      _twoStudies = two;
      _intradayFocusIndex = null;
    });
  }

  @override
  void initState() {
    super.initState();
    // Keep one request in flight through a slow response, within the
    // ordinary 15-second candle cycle. Quotes retain their short timeout.
    _quoteDataSource =
        TencentQuoteDataSource(historyTimeout: const Duration(seconds: 14));
    _configureTabs();
    _tradeDetailsScroll.addListener(_handleTradeDetailsScroll);
    if (_hasSymbol) {
      _loadTencentData();
      _startIntradayAutoRefresh();
    }
  }

  @override
  void didUpdateWidget(covariant TencentStockChartPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_embedded || widget.showQuoteHeader) _overviewOpen = false;
    if (!widget.showQuoteHeader) _quoteDetailsOpen = false;
    if (oldWidget.symbol != widget.symbol ||
        oldWidget.supplementBeijingAverage != widget.supplementBeijingAverage) {
      _intradayRefreshTimer?.cancel();
      final previous = _tabController.index;
      _tabController.removeListener(_handleTabChanged);
      _tabController.dispose();
      _configureTabs(previous);
      _clearMarketData();
      _firstStudy = _MinuteStudy.volume;
      _twoStudies = false;
      _hiddenOptions.remove(_ChartOption.depth);
      _hiddenOptions.add(_ChartOption.afterHours);
      _loadTencentData();
      if (_hasSymbol) {
        _startIntradayAutoRefresh();
      }
      return;
    }

    if (widget.refreshToken != oldWidget.refreshToken && _hasSymbol) {
      _loadTencentData();
    }
    if (oldWidget.autoRefreshSeconds != widget.autoRefreshSeconds &&
        _hasSymbol) {
      _startIntradayAutoRefresh();
      for (final period in _candleTimers.keys.toList()) {
        _scheduleCandleRefresh(period);
      }
    }
  }

  @override
  void dispose() {
    _lineDismiss?.cancel();
    _intradayRefreshTimer?.cancel();
    _cancelSlowTimers();
    _cancelCandleTimers();
    final entry = _expandedEntry;
    _expandedEntry = null;
    entry?.remove();
    _quoteDataSource.close();
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _tradeDetailsScroll.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (mounted) {
      setState(() {
        if (_tabController.index != 0) {
          _intradayFocusIndex = null;
        }
        if (_tabController.index != 4) {
          _fiveDayFocusIndex = null;
        }
      });
    }
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == 0) {
      _refreshIntradayOnly();
    } else {
      _refreshVisibleCandles();
    }
  }

  int get _priceDecimals => _market == TencentMarket.mainland
      ? tencentPriceDecimals(_symbol)
      : _snapshot?.decimals ?? tencentPriceDecimals(_symbol);
  bool get _isHkIndex => isTencentHkIndex(_symbol);
  bool get _isUkStock =>
      _market == TencentMarket.uk && !isTencentUkIndex(_symbol);
  bool get _usesStockMinute =>
      _market.usesUsMinute && !isTencentOverseasIndex(_symbol);
  bool get _showVolume =>
      hasTencentVolume(_symbol) && _enabled(_ChartOption.volume);

  LiveQuoteComparison? _liveComparison(_Feed feed) {
    if (!_usesStockMinute || _overviewOpen || _symbolIssue != null) return null;
    final quote = _isUkStock ? _ukQuote : _snapshot;
    if (quote == null) return null;
    final bar =
        _periodCounts.containsKey(feed) ? _candles(feed).lastOrNull : null;
    if (bar is TencentCandle && (bar.missingPrice || bar.hasRangeConflict)) {
      return null;
    }
    final minute = feed == _Feed.minute ? _visibleIntraday.lastOrNull : null;
    return compareLiveQuote(
      tr: _tr,
      symbol: _symbol,
      quote: quote,
      period: feed.name,
      price: _quotePrice(quote.last),
      bar: bar is TencentCandle ? bar : null,
      minute: minute is TencentMinutePoint ? minute : null,
    );
  }

  // Never carry a reference label into another date or past a reported
  // trade. UK listing status comes from a separate snapshot request.
  bool _zeroVolumeReference(DateTime date, double? volume) {
    if ((_market != TencentMarket.hongKong && !_market.usesUsMinute) ||
        isTencentOverseasIndex(_symbol) ||
        volume != 0 ||
        _intradayLine.isEmpty ||
        !DateUtils.isSameDay(date, _intradayLine.last.time)) {
      return false;
    }
    final quote = _snapshot;
    final day = _dayCandles.lastOrNull;
    if (_market.usesUsMinute &&
        (quote == null ||
            _referenceLabel(quote) != null ||
            !DateUtils.isSameDay(date, quote.time) ||
            quote.volume != 0)) {
      return false;
    }
    if (_market == TencentMarket.us &&
        (quote?.last == null ||
            (DateUtils.isSameDay(date, day?.time) && day?.volume != 0) ||
            _fiveDayLine.reversed
                .takeWhile((p) => DateUtils.isSameDay(date, p.time))
                .whereType<TencentMinutePoint>()
                .any((p) => (p.cumulativeVolume ?? 0) > 0))) {
      return false;
    }
    if (quote?.isInactive == true ||
        (DateUtils.isSameDay(date, quote?.time) && (quote?.volume ?? 0) > 0) ||
        (DateUtils.isSameDay(date, day?.time) && (day?.volume ?? 0) > 0)) {
      return false;
    }
    return _intradayLine.every((p) =>
        p is TencentMinutePoint && p.isReference && p.cumulativeVolume == 0);
  }

  bool get _hasSymbol => _symbol.isNotEmpty;

  bool get _hasMarketData =>
      _snapshot != null ||
      _intradayLine.isNotEmpty ||
      _fiveDayLine.isNotEmpty ||
      _dayCandles.isNotEmpty ||
      _weekCandles.isNotEmpty ||
      _monthCandles.isNotEmpty ||
      (_orderBook?.sells.isNotEmpty ?? false) ||
      (_orderBook?.buys.isNotEmpty ?? false) ||
      (_currentTrades?.trades.isNotEmpty ?? false);

  bool _isCurrentRequest(int generation) =>
      mounted && generation == _requestGeneration;

  void _clearMarketData() {
    _minutePeriod = null;
    _periodsOpen = false;
    _reportedSymbol = false;
    _session = null;
    _snapshot = null;
    _extendedQuote = null;
    _ukQuoteUnits.clear();
    _otherUkPrices.clear();
    _conflictingVolumes = null;
    _symbolIssue = null;
    _candleEvents = const {};
    _olderSplits.clear();
    _intradayRightTab = 0;
    _overviewOpen = false;
    _quoteDetailsOpen = false;
    _refreshAllOnClose = false;
    _refreshOnFirstMinute = false;
    _dayCandles = const [];
    _weekCandles = const [];
    _monthCandles = const [];
    _intradayLine = const [];
    _regularMinutes = null;
    _fiveDaySource = const [];
    _fiveDayLine = const [];
    _fiveMinuteLine = const [];
    _orderBook = null;
    _tradeBatch = null;
    _resetTradeDetails(expanded: false);
    _intradayFocusIndex = null;
    _fiveDayFocusIndex = null;
  }

  void _startIntradayAutoRefresh() {
    _intradayRefreshTimer?.cancel();
    final refreshSeconds =
        widget.autoRefreshSeconds < 1 ? 1 : widget.autoRefreshSeconds;
    _intradayRefreshTimer = Timer.periodic(
      Duration(seconds: refreshSeconds),
      (_) => _refreshIntradayOnly(),
    );
  }

  void _loadTencentData() {
    _requestGeneration++;
    _symbolIssue = null;
    _cancelCandleTimers();
    _cancelSlowTimers();
    _pending.clear();
    _completed.clear();
    _failed.clear();
    if (!_hasSymbol) return;
    _refreshIntradayOnly();
    _refreshCandles();
  }

  void _refreshCandles() {
    if (!_market.hasHistory) return;
    _candleGeneration++;
    _refreshAllOnClose = _overviewOpen;
    _cancelCandleTimers();
    for (final period in _periodCounts.keys) {
      _slowTimers.remove(period)?.cancel();
      _pending.remove(period);
      _completed.remove(period);
      if (!_overviewOpen) _loadCandles(period);
    }
  }

  void _cancelCandleTimers() {
    for (final refresh in _candleTimers.values) {
      refresh.timer.cancel();
    }
    _candleTimers.clear();
    _recheckTimer?.cancel();
    _recheckTimer = null;
    _rechecked.clear();
    _candleWarnings.clear();
  }

  void _scheduleCandleRefresh(_Feed period) {
    _candleTimers[period]?.timer.cancel();
    // Full adjusted history is more expensive than a minute snapshot.
    final seconds =
        widget.autoRefreshSeconds < 15 ? 15 : widget.autoRefreshSeconds;
    final interval = Duration(seconds: seconds);
    final due = DateTime.now().add(interval);
    final timer = Timer(interval, () {
      _candleTimers.remove(period);
      _refreshVisibleCandles();
    });
    _candleTimers[period] = (timer: timer, due: due);
  }

  void _refreshVisibleCandles() {
    if (!mounted ||
        !_hasSymbol ||
        _symbolIssue != null ||
        _tabController.indexIsChanging) {
      return;
    }
    final visible = _visibleFeed;
    if (!_periodCounts.containsKey(visible)) return;
    _checkOlderSplits();
    // Do not reset the loading state or retire other periods' pending requests.
    if (!_candleTimers.containsKey(visible)) {
      _loadCandles(visible);
    } else {
      _scheduleRecheck(visible);
    }
    final last = _candles(visible).lastOrNull;
    if (visible != _Feed.day &&
        last != null &&
        _needsCloseCheck(last) &&
        !_candleTimers.containsKey(_Feed.day)) {
      _loadCandles(_Feed.day);
    }
  }

  void _refreshIntradayOnly() {
    if (!mounted || !_hasSymbol || _symbolIssue != null) return;
    final market = _market;
    if (market == TencentMarket.uk || !market.hasHistory) {
      _request(_Feed.snapshot, () => _quoteDataSource.fetchSnapshot(_symbol),
          (quote) => _applyQuote(quote, fiveDay: false, snapshotOnly: true));
    }
    if (!market.hasHistory) return;
    _request(
        _Feed.minute,
        () => _quoteDataSource.fetchMinuteQuote(_symbol,
            supplementBeijingAverage: widget.supplementBeijingAverage),
        (quote) => _applyQuote(quote, fiveDay: false));
    if (market.hasFiveDay) {
      _request(_Feed.fiveDay, () => _quoteDataSource.fetchFiveDayQuote(_symbol),
          (quote) => _applyQuote(quote, fiveDay: true));
    }
    if (market.hasTrades &&
        !isTencentUsIndex(_symbol) &&
        (!_embedded || !isTencentMainlandIndex(_symbol))) {
      _request(_Feed.trades, () => _quoteDataSource.fetchTrades(_symbol),
          _applyRecentTrades);
    }
  }

  void _cancelSlowTimers() {
    for (final timer in _slowTimers.values) {
      timer.cancel();
    }
    _slowTimers.clear();
  }

  String? get _slowNotice {
    if (_overviewOpen) return null;
    final active = _visibleFeed;
    if (_slowTimers[active]?.isActive == false) {
      return _tr('{0}响应较慢，仍在加载', [_tr(_tabs[_tabController.index].label)]);
    }
    if (active == _Feed.minute &&
        _slowTimers[_Feed.trades]?.isActive == false) {
      return _tr('成交明细响应较慢，仍在加载');
    }
    return null;
  }

  // Serialize each feed independently. Slow K-line requests must not hold up
  // an intraday tick, and a superseded response must not unlock a newer load.
  Future<void> _request<T>(
    _Feed feed,
    Future<T> Function() fetch,
    void Function(T) apply,
  ) async {
    if (!_pending.add(feed)) return;
    final generation = _requestGeneration;
    final candleGeneration = _candleGeneration;
    if (_periodCounts.containsKey(feed) ||
        feed == _Feed.fiveDay ||
        feed == _Feed.trades) {
      _slowTimers[feed] = Timer(_quoteDataSource.timeout, () {
        if (mounted && _slowNotice != null) setState(() {});
      });
    }
    final result = await _tryQuote(fetch());
    if (_periodCounts.containsKey(feed) &&
        candleGeneration != _candleGeneration) {
      return;
    }
    if (!_isCurrentRequest(generation)) return;
    setState(() {
      _slowTimers.remove(feed)?.cancel();
      _pending.remove(feed);
      _completed.add(feed);
      if (result == null) {
        _failed.add(feed);
      } else {
        _failed.remove(feed);
        apply(result);
      }
    });
    if (_periodCounts.containsKey(feed)) _checkOlderSplits();
    // The freshness timer starts with the request. If it expired while this
    // request was in flight, catch up now without overlapping the two loads.
    if (_periodCounts.containsKey(feed) && !_candleTimers.containsKey(feed)) {
      _refreshVisibleCandles();
    }
    // US listings must pass the venue check in the single-session response
    // before a parallel history request can confirm the selection.
    if (!_reportedSymbol &&
        _symbolIssue == null &&
        (_market != TencentMarket.us ||
            (_completed.contains(_Feed.minute) &&
                !_failed.contains(_Feed.minute))) &&
        _hasMarketData) {
      _reportedSymbol = true;
      widget.onSymbolLoaded?.call(_symbol);
    }
  }

  void _applyOlderSplits() => setState(_updateCandleEvents);

  // A slow replica can report an old quote even on a successful request.
  // A single extra read of the visible period leaves its normal timer intact.
  void _scheduleRecheck(_Feed period) {
    const delay = Duration(seconds: 2);
    final refresh = _candleTimers[period];
    if (refresh == null ||
        period != _visibleFeed ||
        _market == TencentMarket.us ||
        (!_isUkStock && !_candleWarnings.containsKey(period)) ||
        _rechecked.contains(period) ||
        _pending.contains(period) ||
        _tabController.indexIsChanging) {
      return;
    }
    _recheckTimer?.cancel();
    _recheckTimer = Timer(delay, () {
      // Another period can expire just before this one. Let the regular
      // request take over if it is imminent or its cycle already changed.
      if (!mounted ||
          period != _visibleFeed ||
          _tabController.indexIsChanging ||
          refresh.timer != _candleTimers[period]?.timer ||
          refresh.due.difference(DateTime.now()) <= delay ||
          _pending.contains(period)) {
        return;
      }
      // A UK snapshot can finish after the candle from the same polling
      // cycle. Compare the currently accepted pair only when the timer fires.
      if (_isUkStock
          ? _failed.contains(period) || _liveComparison(period)?.recheck != true
          : !_candleWarnings.containsKey(period)) {
        return;
      }
      _rechecked.add(period);
      _loadCandles(period, recheck: true);
    });
  }

  void _loadCandles(_Feed period, {bool recheck = false}) {
    if (_pending.contains(period)) return;
    if (!recheck) {
      _rechecked.remove(period);
      _scheduleCandleRefresh(period);
    }
    _request(
        period,
        () => _quoteDataSource.fetchKline(_symbol,
            period: period.name, count: _periodCounts[period]!), (response) {
      final previous = _candles(period);
      if (previous.isNotEmpty && response.isEmpty) {
        _failed.add(period);
        return;
      }
      var candles = response;
      if (previous.isNotEmpty &&
          TencentQuoteHistory.isOlder(response.last, previous.last)) {
        candles = previous;
      } else if (_domesticOrHongKong) {
        candles = _quoteHistory.chooseCandles(_symbol, period.name, response);
      }
      final last = candles.lastOrNull;
      _candleWarnings.remove(period);
      if (!identical(candles, response) && _usesStockMinute && last != null) {
        // A valid but older reply must not obscure independently verified
        // split information or advertise a failed network request.
        final date = _dateLabel(last.time);
        _candleWarnings[period] = ChartMessage('行情回退，保留 {0} 的数据', [date]);
      } else if (!identical(candles, response)) {
        final stamp = last is TencentCandle ? last.quoteTime : null;
        if (stamp == null || !_domesticOrHongKong) {
          _failed.add(period);
          return;
        }
        final clock = stamp.toIso8601String().substring(11, 19);
        _candleWarnings[period] =
            ChartMessage('行情回退，保留 {0} 的数据', ['${_dateLabel(stamp)} $clock']);
      } else if (_domesticOrHongKong &&
          last is TencentCandle &&
          last.quoteTime != null &&
          (last.volume ?? 0) > 0) {
        final stamp = last.quoteTime!;
        final lag = quoteLagSeconds(_symbol, stamp, DateTime.now());
        if (lag != null) {
          final clock = stamp.toIso8601String().substring(11, 19);
          _candleWarnings[period] =
              ChartMessage('K线报价 {0} · 收到时已相隔 {1} 秒', [clock, lag]);
        }
      }
      if (_isUkStock &&
          _keepUkClose(period, previous.lastOrNull, candles.lastOrNull)) {
        return;
      }
      switch (period) {
        case _Feed.day:
          _dayCandles = candles;
          _updateFiveDayLine();
        case _Feed.week:
          _weekCandles = candles;
        case _Feed.month:
          _monthCandles = candles;
        default:
          throw ArgumentError.value(period);
      }
      _updateCandleEvents();
      _scheduleRecheck(period);
    });
  }

  List<CandleData> _candles(_Feed period) => switch (period) {
        _Feed.day => _dayCandles,
        _Feed.week => _weekCandles,
        _Feed.month => _monthCandles,
        _ => throw ArgumentError.value(period),
      };

  // A trade or depth snapshot can already be from the opening auction while
  // both chart endpoints still return the previous session.
  void _advanceSession(DateTime? timestamp) {
    if (timestamp == null) return;
    final next = DateUtils.dateOnly(timestamp);
    final previous = _session;
    if (previous != null && !next.isAfter(previous)) return;
    _session = next;
    if (previous == null) return;

    _refreshOnFirstMinute = true;
    _quoteDetailsOpen = false;
    _otherUkPrices.clear();
    _intradayLine = const [];
    _regularMinutes = null;
    _intradayFocusIndex = null;
    _fiveDayFocusIndex = null;
    _orderBook = null;
    _snapshot = null;
    _extendedQuote = null;
    _conflictingVolumes = null;
    _tradeBatch = null;
    _resetTradeDetails(expanded: _intradayDetailsExpanded);
    if (_intradayDetailsExpanded) {
      _tradeDetailsBatch = TencentTradeBatch(date: next);
    }
  }

  // Single-quote endpoints can alternate between different cumulative
  // totals for an identical timestamp and price. Keep the raw snapshot
  // and report both extremes until the next distinct quote arrives.
  void _acceptSnapshot(TencentSnapshot next) {
    final previous = _snapshot;
    _snapshot = next;
    if (_market.hasHistory) return;
    final prior = previous?.volume;
    final volume = next.volume;
    if (previous == null ||
        prior == null ||
        volume == null ||
        previous.time != next.time ||
        previous.code != next.code ||
        previous.last != next.last ||
        previous.status != next.status) {
      _conflictingVolumes = null;
      return;
    }
    if (prior == volume) return;
    final bounds = _conflictingVolumes;
    _conflictingVolumes = (
      low: min(bounds?.low ?? prior, volume),
      high: max(bounds?.high ?? prior, volume),
    );
  }

  void _applyQuote(TencentMinuteQuote quote,
      {required bool fiveDay, bool snapshotOnly = false}) {
    if (!fiveDay && quote.issue != null) {
      // Reject late results for this lookup too. A new search, including a
      // manual retry of the same ticker, starts a fresh generation.
      _requestGeneration++;
      _pending.clear();
      _cancelSlowTimers();
      _cancelCandleTimers();
      _clearMarketData();
      _symbolIssue = quote.issue;
      return;
    }
    if (_domesticOrHongKong) {
      quote = _quoteHistory.chooseQuote(_symbol, quote, fiveDay: fiveDay);
    }
    final points = quote.timeline;
    final book = quote.orderBook;
    // UK replicas can return different dates and units for the same code.
    // Note both units even if the older quote is rejected below.
    if (snapshotOnly && _isUkStock) {
      final unit = quote.snapshot?.currency.trim();
      if (unit != null && unit.isNotEmpty) _ukQuoteUnits.add(unit);
    }
    _advanceSession(book?.quoteTime);
    // An empty or filtered pre-open feed can already belong to the new day.
    _advanceSession(quote.sessionDate);
    _advanceSession(points.lastOrNull?.time);

    final lastBookTime = _orderBook?.quoteTime;
    if (book != null &&
        _belongsToSession(book.quoteTime, _session) &&
        (lastBookTime == null ||
            (book.quoteTime != null &&
                !book.quoteTime!.isBefore(lastBookTime)))) {
      final snapshot = quote.snapshot;
      // A price, change, range and previous close belong to the same reply.
      final keepPrevious = snapshot != null &&
          _usesStockMinute &&
          (isSameSecondRollback(_symbol, _snapshot, snapshot) ||
              (_isUkStock && _keepUkSnapshot(snapshot)));
      if (!keepPrevious) {
        _orderBook = book;
        if (snapshot != null) _acceptSnapshot(snapshot);
      }
    }
    if (_embedded && _market == TencentMarket.us) {
      final current = _snapshot;
      bool matches(TencentExtendedQuote value) =>
          current != null &&
          current.code == value.code &&
          current.last == value.regularClose &&
          DateUtils.isSameDay(current.time, value.time) &&
          _belongsToSession(value.time, _session);
      final prior = _extendedQuote;
      if (prior != null && !matches(prior)) _extendedQuote = null;
      final next = quote.extendedQuote;
      if (next != null &&
          matches(next) &&
          (_extendedQuote == null ||
              !next.time.isBefore(_extendedQuote!.time))) {
        _extendedQuote = next;
      }
    }
    if (snapshotOnly) {
      if (quote.snapshot == null && _snapshot != null) {
        _failed.add(_Feed.snapshot);
      }
      return;
    }
    if (points.isEmpty) {
      if (_session != null && _intradayLine.isEmpty) {
        _refreshOnFirstMinute = true;
      }
      return;
    }
    final last = points.last.time;
    if (fiveDay &&
        (_fiveDayLine.isEmpty || !last.isBefore(_fiveDayLine.last.time))) {
      _fiveDaySource = points;
      _updateFiveDayLine();
    }
    if (!_belongsToSession(last, _session)) {
      if (_intradayLine.isEmpty) _refreshOnFirstMinute = true;
      return;
    }
    final current = _intradayLine.lastOrNull?.time;
    if (current == null ||
        last.isAfter(current) ||
        (!fiveDay && last == current)) {
      final incoming = fiveDay ? _pickLatestDayLine(points) : points;
      _intradayLine = _usesStockMinute
          ? markMinuteRevisions(_intradayLine, incoming, _market)
          : incoming;
      _regularMinutes = _regularSession(_intradayLine);
      // Wait for the first real minute so the pre-open poll does not leave
      // yesterday's closing candles cached for the entire trading day.
      if (_refreshOnFirstMinute) {
        _refreshOnFirstMinute = false;
        _refreshCandles();
      }
    }
  }

  TencentTradeBatch? get _currentTrades =>
      _belongsToSession(_tradeBatch?.date, _session) ? _tradeBatch : null;

  void _applyRecentTrades(TencentTradeBatch incoming) {
    if (!incoming.hasNewTradesSince(_tradeBatch)) return;
    final session = _session;
    if (session != null && incoming.date?.isBefore(session) == true) return;
    _advanceSession(incoming.date);
    _tradeBatch = incoming;
    if (_intradayDetailsExpanded && _atLatestTrades) _syncLatestTrades();
  }

  bool get _atLatestTrades =>
      !_tradeDetailsScroll.hasClients || _tradeDetailsScroll.offset <= 0;

  bool get _hasNewTrades {
    final latest = _currentTrades;
    return latest != null &&
        _tradeDetailsBatch != null &&
        latest.hasNewTradesSince(_tradeDetailsBatch);
  }

  // While reading history keep the visible rows and the pagination cursor
  // together. Only prepend a verified overlap once the user returns to the top.
  void _syncLatestTrades() {
    if (!_hasNewTrades) return;
    final recent = _currentTrades!;
    final previous = _tradeDetailsBatch!;
    if (_awaitingFirstPage) {
      _tradeDetailsBatch = recent;
      return;
    }
    _resetTradeDetails(expanded: true);
    try {
      _tradeDetailsBatch = recent.appendOlder(previous);
    } on FormatException {
      // A gap (e.g. after being offline) is safer to fetch again than to guess.
      _tradeDetailsBatch = recent;
    }
  }

  bool get _hasMoreTradeDetails =>
      _hasSymbol &&
      (_awaitingFirstPage || _tradeDetailsBatch?.nextSequence != null);

  void _resetTradeDetails({required bool expanded}) {
    _tradeDetailsRevision++;
    _tradeReadingOffset = 0;
    _intradayDetailsExpanded = expanded;
    _tradeDetailsBatch = null;
    _awaitingFirstPage = false;
    _isLoadingTradeDetails = false;
    _tradeDetailsLoadFailed = false;
  }

  void _toggleTradeDetails() {
    setState(() {
      _resetTradeDetails(expanded: !_intradayDetailsExpanded);
      if (_intradayDetailsExpanded) {
        // Pin the preview to its own records until the 100-row page arrives.
        _awaitingFirstPage = true;
        _tradeDetailsBatch =
            _currentTrades ?? TencentTradeBatch(date: _session);
      }
    });
    if (_intradayDetailsExpanded) unawaited(_loadTradeDetails());
  }

  void _jumpToLatestTrades() {
    _tradeReadingOffset = 0;
    if (_tradeDetailsScroll.hasClients) _tradeDetailsScroll.jumpTo(0);
    if (_hasNewTrades) setState(_syncLatestTrades);
  }

  void _handleTradeDetailsScroll() {
    final position = _tradeDetailsScroll.position;
    _tradeReadingOffset = position.pixels
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (_atLatestTrades && _hasNewTrades) {
      setState(_syncLatestTrades);
      return;
    }
    if (position.extentAfter < 180 && !_tradeDetailsLoadFailed) {
      unawaited(_loadTradeDetails());
    }
  }

  Future<void> _loadTradeDetails() async {
    if (!_intradayDetailsExpanded ||
        !_hasMoreTradeDetails ||
        _isLoadingTradeDetails) {
      return;
    }
    final revision = _tradeDetailsRevision;
    final existing = _awaitingFirstPage ? null : _tradeDetailsBatch;
    setState(() {
      _isLoadingTradeDetails = true;
      _tradeDetailsLoadFailed = false;
    });
    try {
      var page = await _quoteDataSource.fetchTrades(
        _symbol,
        limit: 100,
        throughSequence: existing?.nextSequence,
      );
      if (!mounted || revision != _tradeDetailsRevision) return;
      final widerCursor = existing?.widerOverlapCursor(page);
      if (widerCursor != null) {
        page = await _quoteDataSource.fetchTrades(
          _symbol,
          limit: 100,
          throughSequence: widerCursor,
        );
        if (!mounted || revision != _tradeDetailsRevision) return;
      }
      // An empty first page carries no prints to merge. Historical tickers
      // may report a different date on each replica. Never adopt that date
      // or discard an already visible preview on an empty response.
      if (page.trades.isEmpty && existing == null) {
        setState(() {
          _awaitingFirstPage = false;
          _isLoadingTradeDetails = false;
        });
        return;
      }
      if (!_belongsToSession(page.date, _session)) {
        throw const FormatException('Unexpected trading day');
      }
      final preview = _tradeDetailsBatch;
      final readingPreview = existing == null &&
          !_atLatestTrades &&
          preview != null &&
          preview.trades.isNotEmpty;
      final merged = existing != null
          ? existing.appendOlder(page)
          : readingPreview
              ? preview.appendOlder(page)
              : page;
      setState(() {
        _tradeDetailsBatch = merged;
        _awaitingFirstPage = false;
        _isLoadingTradeDetails = false;
        if (existing == null) {
          _applyRecentTrades(page);
          if (_atLatestTrades) _syncLatestTrades();
        }
      });
    } catch (_) {
      if (!mounted || revision != _tradeDetailsRevision) return;
      setState(() {
        _isLoadingTradeDetails = false;
        _tradeDetailsLoadFailed = true;
      });
    }
  }

  // Mobile browsers can send a compatibility mouse move at the tap location
  // after touch-up. Only ignore that first hover, allowing a real mouse to
  // take over immediately on hybrid devices.
  void _endLineTouch(PointerUpEvent event, VoidCallback clear) {
    _touchRelease =
        event.kind == PointerDeviceKind.touch ? event.position : null;
    if (_embedded && event.kind == PointerDeviceKind.touch) {
      _lineDismiss?.cancel();
      _lineDismiss = Timer(const Duration(seconds: 2), clear);
    } else {
      clear();
    }
  }

  bool _isTouchHover(PointerHoverEvent event) {
    final release = _touchRelease;
    _touchRelease = null;
    return release != null && (release - event.position).distanceSquared <= 2;
  }

  void _updateIntradayFocus(
      Offset localPos, Size chartSize, List<LinePoint> points) {
    if (!chartSize.contains(localPos)) {
      _clearIntradayFocus();
      return;
    }
    final idx = _nearestLinePointIndex(
      localPos.dx,
      chartSize.width,
      points,
      embedded: _embedded,
      mode: _TimeAxisMode.intraday,
      market: _market,
    );
    if (idx != null &&
        (_intradayFocusIndex != idx || (_embedded && localPos.dy != _focusY))) {
      setState(() {
        _intradayFocusIndex = idx;
        _focusY = localPos.dy;
      });
    }
  }

  void _clearIntradayFocus() {
    if (_intradayFocusIndex != null) {
      setState(() => _intradayFocusIndex = null);
    }
  }

  void _updateFiveDayFocus(
      Offset localPos, Size chartSize, List<LinePoint> points) {
    if (!chartSize.contains(localPos)) {
      _clearFiveDayFocus();
      return;
    }
    final idx = _nearestLinePointIndex(
      localPos.dx,
      chartSize.width,
      points,
      embedded: _embedded,
      mode: _TimeAxisMode.multiDay,
      market: _market,
    );
    if (_fiveDayFocusIndex != idx ||
        (_embedded && idx != null && localPos.dy != _focusY)) {
      setState(() {
        _fiveDayFocusIndex = idx;
        _focusY = localPos.dy;
      });
    }
  }

  void _clearFiveDayFocus() {
    if (_fiveDayFocusIndex != null) {
      setState(() => _fiveDayFocusIndex = null);
    }
  }

  bool _needsCloseCheck(CandleData candle) =>
      _priceDecimals == 3 &&
      candle is TencentCandle &&
      !candle.missingClose &&
      !candle.hasRangeConflict &&
      candle.closeDecimals == 2;

  // Keep historical bars intact. If a more precise daily close explains
  // the rounding, put it next to the selected bar rather than in its OHLC.
  String? _closeNote(CandleData bar, TencentCandle? daily, int quoteDecimals) {
    if (bar is! TencentCandle) return null;
    if (bar.missingClose) return _tr('收盘价不可用');
    if (bar.hasRangeConflict) return _tr('高低价异常');
    // Keep the selected ex-date visible even after the current session moves on.
    if (bar.distribution != null) return _tr('除息');
    final digits = bar.closeDecimals;
    if (daily != null &&
        !daily.missingClose &&
        !daily.hasRangeConflict &&
        daily.isAdjusted == bar.isAdjusted &&
        daily.closeDecimals > digits &&
        daily.close != bar.close &&
        (daily.close - bar.close).abs() <= 0.5 / pow(10, digits) + 1e-9) {
      return _tr('日K {0}', [daily.close.toStringAsFixed(daily.closeDecimals)]);
    }
    if (digits >= quoteDecimals) return null;
    return digits == 0 ? _tr('收盘仅报整数') : _tr('收盘仅{0}位小数', [digits]);
  }

  // Only substitute an independently reported close for the exact same
  // trading date. Preserve the original period OHLC and volume otherwise.
  double? _confirmedClose(CandleData latest) {
    final day = _dayCandles.lastOrNull;
    if (!_needsCloseCheck(latest) ||
        latest is! TencentCandle ||
        day is! TencentCandle ||
        day.missingClose ||
        day.hasRangeConflict ||
        day.isAdjusted != latest.isAdjusted ||
        day.closeDecimals < _priceDecimals ||
        !DateUtils.isSameDay(day.time, latest.time) ||
        day.close < latest.low ||
        day.close > latest.high ||
        (day.close - latest.close).abs() > 0.005000001) {
      return null;
    }
    return day.close;
  }

  List<CandleData> _displayCandles(List<CandleData> candles) {
    if (candles.isEmpty) return candles;
    final last = candles.last;
    final close = _confirmedClose(last);
    if (close == null || close == last.close) return candles;
    return [
      ...candles.take(candles.length - 1),
      CandleData(
          time: last.time,
          open: last.open,
          high: last.high,
          low: last.low,
          close: close,
          volume: last.volume)
    ];
  }

  String? _historyNotice(DateTime? last, {bool showCutoff = true}) {
    if (last == null) return null;
    final reference = _session ?? _dayCandles.lastOrNull?.time;
    if (_snapshot?.isInactive == true ||
        (reference != null && last.isBefore(DateUtils.dateOnly(reference)))) {
      return _tr('历史行情 · 截至 {0}', [_dateLabel(last)]);
    }
    if (!showCutoff) return null;
    final completed = lastCompletedSession(_market.name, DateTime.now());
    if (DateTime.utc(last.year, last.month, last.day).isBefore(completed)) {
      return _tr('行情截至 {0}', [_dateLabel(last)]);
    }
    return null;
  }

  // A rate computed before rounding can differ substantially even when
  // the last and previous close did not round to the same price.
  bool get _roundedIntradayChange {
    final quote = _snapshot;
    if (quote == null || quote.isInactive) return false;
    final last = quote.last;
    final prior = _orderBook?.previousClose;
    final rate = quote.changePercent;
    if (last == null || prior == null || prior <= 0 || rate == null) {
      return false;
    }
    if (last == prior) return rate != 0;
    final end = _intradayLine.lastOrNull;
    if (!_market.usesUsMinute ||
        end == null ||
        !DateUtils.isSameDay(quote.time, end.time) ||
        end.value != last) {
      return false;
    }
    // Allow half a percentage tick (0.005 percentage points). Attribute
    // a larger discrepancy to rounding only within half a tick per price.
    final ratio = 1 + rate / 100;
    final difference = (last - prior * ratio).abs();
    final rateAllowance = prior * 0.005 / 100 + 1e-12;
    final halfTick = 0.5 * pow(10, -quote.decimals);
    return difference > rateAllowance &&
        difference <= rateAllowance + halfTick * (1 + ratio.abs());
  }

  // A retired code can still have five-day records years beyond its last
  // candle. Compare calendar dates, not the minute and midnight timestamps.
  ({String label, DateTime date})? get _availableCandle {
    for (final period in _tabs) {
      if (!_periodCounts.containsKey(period.feed)) continue;
      final last = _candles(period.feed).lastOrNull;
      if (last != null) return (label: _tr(period.label), date: last.time);
    }
    return null;
  }

  DateTime? get _newerFiveDay {
    final last = _fiveDayLine.lastOrNull?.time;
    if (last == null ||
        _overviewOpen ||
        _visibleFeed != _Feed.minute ||
        _visibleIntraday.isNotEmpty) {
      return null;
    }
    final candle = _availableCandle;
    if (candle != null &&
        !DateUtils.dateOnly(last).isAfter(DateUtils.dateOnly(candle.date))) {
      return null;
    }
    return last;
  }

  String? _quoteStatus({String? retainedNotice}) {
    if (!_hasSymbol) return null;
    if (_symbolIssue == TencentSymbolIssue.wrongVenue) {
      return _tr('美股代码与交易所不匹配，请核对后缀或使用简码');
    }
    if (_symbolIssue == TencentSymbolIssue.notFound) {
      return _tr('未查询到行情，请核对股票代码');
    }
    // Re-polling a previously completed feed must not invalidate the result
    // of the initial lookup while another feed is still refreshing.
    if (!_hasMarketData && _session == null && _completed.isNotEmpty) {
      if (!_pending.every(_completed.contains)) return null;
      return _failed.isNotEmpty
          ? _tr('腾讯数据加载失败，暂无可展示行情')
          : _tr('未查询到行情，请核对股票代码');
    }
    final feed = _visibleFeed;
    if (_overviewOpen) return _failed.contains(feed) ? _tr('报价刷新失败') : null;
    final tabLabel = _tr(_tabs[_tabController.index].label);
    if (!_completed.contains(feed)) return null;
    if (feed == _Feed.snapshot) {
      if (_failed.contains(feed)) return _tr('行情刷新失败');
      return _snapshot == null ? _tr('未查询到行情，请核对股票代码') : null;
    }
    if (feed == _Feed.minute || feed == _Feed.fiveDay) {
      final minute = feed == _Feed.minute;
      final line = minute ? _visibleIntraday : _fiveDayLine;
      if (_failed.contains(feed) &&
          (!minute || !_market.hasFiveDay || _failed.contains(_Feed.fiveDay))) {
        return _tr('{0}行情刷新失败', [tabLabel]);
      }
      if (line.isEmpty) {
        if (!minute) return _tr('暂无五日数据');
        if (_market == TencentMarket.uk && _snapshot == null) {
          if (_failed.contains(_Feed.snapshot)) return _tr('报价刷新失败');
          if (!_completed.contains(_Feed.snapshot)) return null;
        }
        if (_market.hasFiveDay && !_completed.contains(_Feed.fiveDay)) {
          return null;
        }
        if (_newerFiveDay != null) return _tr('暂无当日分时');
        if (_availableCandle case final candle?) {
          return _tr(
              '暂无当日分时 · {0}截至 {1}', [candle.label, _dateLabel(candle.date)]);
        }
        if (_session != null) {
          return _tr('暂无当日分时 · {0}', [_dateLabel(_session!)]);
        }
        return _hasMarketData ? _tr('暂无分时数据') : null;
      }
      if (minute && _failed.contains(_Feed.snapshot)) return _tr('报价刷新失败');
      if (minute && _failed.contains(_Feed.trades)) return _tr('成交明细刷新失败');
      return _lineNotice(line, minute: minute);
    }

    final last = _candles(feed).lastOrNull;
    if (_failed.contains(feed)) {
      final suffix =
          last == null ? '' : _tr(' · 保留至 {0}', [_dateLabel(last.time)]);
      return _tr('{0}行情加载失败{1}', [tabLabel, suffix]);
    }
    if (last == null) return _tr('暂无{0}数据', [tabLabel]);
    final notices = <String>[
      if (retainedNotice != null) retainedNotice,
      if (_olderSplits.failed && _needsActionHistory(feed))
        _tr('历史拆合股未核实，指标暂不显示'),
      if (_historyNotice(last.time) case final history?) history,
      if (_candleEvents[feed] case final events?) ...[
        for (final notice in events.notices) notice.format(_tr),
        if (events.indices.isNotEmpty && !_needsActionHistory(feed))
          _tr('指标分段计算'),
      ],
      if (_ukCloseNotice(feed, last) case final warning?) warning,
      if (feed == _Feed.day) ...[
        if (_zeroVolumeReference(last.time, last.volume))
          _tr('{0} 成交量为零，日K价格为参考报价', [_dateLabel(last.time)]),
        if (_distributionNotice case final warning?) warning,
        if (_usCloseNotice(_intradayLine, requireDay: true) case final warning?)
          warning,
        if (_ukDayNotice case final warning?) warning,
        if (_ukPriorNotice case final warning?) warning,
        if (_mainlandCloseNotice(_intradayLine) case final warning?) warning,
      ],
    ];
    if (_needsCloseCheck(last)) {
      final confirmed = feed == _Feed.day ? null : _confirmedClose(last);
      if (confirmed == null) {
        notices
            .add(_tr('末根收盘价精度有限 · 接口原值 {0}', [last.close.toStringAsFixed(2)]));
      } else if (confirmed != last.close) {
        notices.add(_tr('末根采用当日K收盘价 · {0}', [_dateLabel(last.time)]));
      }
    }
    return notices.isEmpty ? null : notices.join(' · ');
  }

  void _retryFeed(_Feed feed) {
    if (_olderSplits.failed &&
        _needsActionHistory(feed) &&
        !_failed.contains(feed)) {
      _checkOlderSplits();
    } else if (_periodCounts.containsKey(feed)) {
      _completed.remove(feed);
      _loadCandles(feed);
    } else {
      _loadTencentData();
    }
  }

  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: _tr.direction, child: _buildContent());

  Widget _buildContent() {
    final active = _visibleFeed;
    final last = _periodCounts.containsKey(active) &&
            _domesticOrHongKong &&
            _symbolIssue == null &&
            !_overviewOpen
        ? _candles(active).lastOrNull
        : null;
    final stamp = last is TencentCandle ? last.quoteTime : null;
    final minutes = _embedded ? _minutePeriod : null;
    if (minutes != null && _symbolIssue == null) {
      return _chartFrame(
          body: Column(children: [
        _embeddedTabs(null),
        if (_periodsOpen) _morePeriods(),
        Expanded(
            child: _MinuteKChart(
          key: ValueKey((_symbol, minutes)),
          locale: widget.locale,
          symbol: _symbol,
          minutes: minutes,
          volumeUnit: _candleVolumeUnit,
          showVolume: _showVolume,
          refresh: widget.refreshToken + _minuteRefresh,
          interval: widget.autoRefreshSeconds,
        )),
      ]));
    }
    final candleWarning =
        _failed.contains(active) ? null : _candleWarnings[active]?.format(_tr);
    final warning = _slowNotice ?? candleWarning;
    // Snapshot comparisons and rounding checks must not insert rows
    // above the intraday plot. Keep the precision guard on the axis.
    final comparison = active == _Feed.minute ? null : _liveComparison(active);
    final retained = _usesStockMinute ? candleWarning : null;
    final quoteStatus =
        (stamp == null && comparison == null ? _slowNotice : null) ??
            _quoteStatus(retainedNotice: comparison == null ? retained : null);
    final fiveDay = quoteStatus == null ? null : _newerFiveDay;
    final loading =
        _hasSymbol && _symbolIssue == null && !_completed.contains(active);
    return _chartFrame(
      body: Column(
        children: [
          if (!_embedded &&
              !widget.showQuoteHeader &&
              _market.hasHistory &&
              (_market != TencentMarket.mainland ||
                  _snapshot?.currency.isNotEmpty == true ||
                  _overviewOpen) &&
              _symbolIssue == null &&
              _hasSymbol)
            _buildMarketStrip(),
          if (_tabs.length > 1 && !_overviewOpen && _symbolIssue == null)
            _embedded ? _embeddedTabs(stamp) : _buildPeriodTabs(),
          if (_embedded && _periodsOpen) _morePeriods(),
          if (loading)
            const LinearProgressIndicator(minHeight: 2)
          else
            ColoredBox(
              color: _embedded ? _embeddedTheme.gridColor : Colors.transparent,
              child: const SizedBox(height: 1, width: double.infinity),
            ),
          if (stamp != null &&
              (_enabled(_ChartOption.quoteTime) ||
                  warning != null ||
                  _failed.contains(active)))
            TencentCandleQuoteTime(
              tr: _tr,
              time: stamp,
              warning: warning,
            ),
          if (comparison != null)
            TencentCandleQuoteTime(
              time: _snapshot!.time,
              label: retained == null
                  ? comparison.label
                  : _tr('{0} · 行情回退', [comparison.label]),
              details: retained == null
                  ? comparison.details
                  : '${comparison.details}\n$retained',
              highlight: comparison.different || retained != null,
              warning: _slowNotice,
            ),
          if (quoteStatus != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline,
                        size: 16, color: Colors.orange),
                    const SizedBox(width: 6),
                    Expanded(
                      child: DefaultTextStyle.merge(
                        style: const TextStyle(color: Color(0xFF6B7785)),
                        child: fiveDay == null
                            ? Text(quoteStatus)
                            : Wrap(spacing: 12, children: [
                                Text(quoteStatus),
                                Text(_tr('五日截至 {0}', [_dateLabel(fiveDay)])),
                                if (_availableCandle case final candle?)
                                  Text(_tr('{0}截至 {1}',
                                      [candle.label, _dateLabel(candle.date)])),
                              ]),
                      ),
                    ),
                    if (fiveDay != null)
                      TextButton(
                        onPressed: () => _tabController.animateTo(_tabs
                            .indexWhere((tab) => tab.feed == _Feed.fiveDay)),
                        child: Text(_tr('查看五日')),
                      ),
                    if (_symbolIssue == null &&
                        (_failed.contains(active) ||
                            (_olderSplits.failed &&
                                _needsActionHistory(active)) ||
                            (active == _Feed.minute && _failed.isNotEmpty) ||
                            (active == _Feed.snapshot && _snapshot == null) ||
                            (_periodCounts.containsKey(active) &&
                                _candles(active).isEmpty)))
                      TextButton(
                        onPressed: () => setState(() => _retryFeed(active)),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(_tr('重试')),
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: _symbolIssue != null
                ? const SizedBox.shrink()
                : !_market.hasHistory
                    ? _buildQuoteOverview()
                    : IndexedStack(
                        index: _overviewOpen ? 1 : 0,
                        sizing: StackFit.expand,
                        children: [
                            // Time advances left to right. Keep the order book on the right.
                            Directionality(
                                textDirection: TextDirection.ltr,
                                child: TabBarView(
                                  key: ValueKey(_symbol),
                                  controller: _tabController,
                                  physics: const NeverScrollableScrollPhysics(),
                                  children: [
                                    _buildIntradayReferenceChart(
                                        _visibleIntraday),
                                    _buildKCompositeChart(_Feed.day),
                                    _buildKCompositeChart(_Feed.week),
                                    _buildKCompositeChart(_Feed.month),
                                    if (_market.hasFiveDay)
                                      _buildFiveDayChart(_fiveDayLine),
                                  ]
                                      .map((chart) =>
                                          _KeepChartAlive(child: chart))
                                      .toList(),
                                )),
                            if (_overviewOpen) _buildQuoteOverview(),
                          ]),
          ),
        ],
      ),
    );
  }

  Widget _chartFrame({required Widget body}) {
    if (!_embedded) return Scaffold(body: _withQuoteHeader(body));
    // From the period bar to the next separator at a width of 390 pt.
    final sizes = widget.referenceHeights;
    final (preferred, fallback) = switch (_visibleFeed) {
      _ when _minutePeriod != null => (sizes?.candles, 561.0),
      _Feed.day || _Feed.week || _Feed.month => (sizes?.candles, 561.0),
      _Feed.fiveDay => (sizes?.fiveDay, 445.0),
      _ => (sizes?.intraday, 517.0),
    };
    final referenceHeight =
        preferred != null && preferred.isFinite && preferred > 0
            ? preferred
            : fallback;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : constraints.constrainWidth(390);
        final inset = _market == TencentMarket.mainland &&
                _regularMinutes != null &&
                (_visibleFeed != _Feed.fiveDay || _minutePeriod != null) &&
                widget.postSessionInset < referenceHeight
            ? widget.postSessionInset
            : 0.0;
        return _inWideFrame(body, width,
            widget.height ?? width * (referenceHeight - inset) / 390);
      },
    );
  }

  Widget _buildPeriodTabs() {
    return Container(
      color: const Color(0xFFF5F5F5),
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => _tabController.animateTo(i),
                child: SizedBox(
                  height: 44,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _tr(_tabs[i].label),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: _tabController.index == i
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _tabController.index == i
                                  ? const Color(0xFF222222)
                                  : const Color(0xFF666666),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        height: 3.5,
                        width: 22,
                        decoration: BoxDecoration(
                          color: _tabController.index == i
                              ? const Color(0xFFF44336)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Reserve enough space for a selected volume and its padding, even with
  // multiple notice lines in landscape. Keep the price panel larger.
  double _volumeHeight(double height, double fraction) =>
      min(height * 0.45, max(32.0, height * fraction));

  Widget _buildFiveDayChart(List<LinePoint> data) {
    final base = _embedded ? _fiveDayReference(data) : null;
    final plot = _linePlot(_visibleFiveDay, base, fiveDay: true);
    if (!_embedded) return plot;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(builder: (context, constraints) {
        return Column(children: [
          if (constraints.maxHeight >= 100)
            _intradayLegend(_visibleFiveDay, base, _fiveDayFocusIndex,
                fiveDay: true),
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _plotControls(plot))),
        ]);
      }),
    );
  }

  Widget _linePlot(List<LinePoint> data, double? base, {bool fiveDay = false}) {
    final mode = fiveDay ? _TimeAxisMode.multiDay : _TimeAxisMode.intraday;
    final regularClose = fiveDay || data.isEmpty
        ? null
        : _market == TencentMarket.mainland
            ? _mainlandCloseMinute
            : exchangeCloseMinute(_market.name, data.first.time);
    final index = fiveDay ? _fiveDayFocusIndex : _intradayFocusIndex;
    final grouped = fiveDay && _groupMinutes;
    final slot = index != null && index >= 0 && index < data.length
        ? index
        : data.length - 1;
    final selected = slot >= 0 ? data[slot] : null;
    final inline = _embedded &&
        (_lotReadout ||
            (!fiveDay && !_isHkIndex && _hkClosingInterval == null)) &&
        selected is TencentMinutePoint &&
        selected.volume != null;
    final clear = fiveDay ? _clearFiveDayFocus : _clearIntradayFocus;
    final update = fiveDay ? _updateFiveDayFocus : _updateIntradayFocus;
    final grid = _embedded
        ? _embeddedTheme.gridColor
        : fiveDay
            ? const Color(0xFFDDE2E8)
            : _chartTheme.gridColor;
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      final fonts = DefaultTextStyle.of(context).style.fontFamilyFallback;
      void focus(Offset point) => update(point, size, data);
      return MouseRegion(
        onHover: (event) {
          if (!_isTouchHover(event)) {
            _lineDismiss?.cancel();
            focus(event.localPosition);
          }
        },
        onExit: (_) => clear(),
        child: Listener(
          onPointerDown: (_) => _lineDismiss?.cancel(),
          onPointerUp: (event) => _endLineTouch(event, clear),
          onPointerCancel: (_) => clear(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (event) => focus(event.localPosition),
            onPanStart: (event) => focus(event.localPosition),
            onPanUpdate: (event) => focus(event.localPosition),
            onPanCancel: _embedded ? null : clear,
            onPanEnd: _embedded ? null : (_) => clear(),
            onTapUp: _embedded ? null : (_) => clear(),
            onTapCancel: clear,
            child: ColoredBox(
              color: _embedded ? Colors.white : const Color(0xFFF4F4F4),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                        child: CustomPaint(
                      painter: _IntradayPricePainter(
                        strings: _tr,
                        embedded: _embedded,
                        regularCloseMinute: regularClose,
                        fontFamilyFallback: fonts,
                        market: _market,
                        priceDecimals: _priceDecimals,
                        points: data,
                        gridColor: grid,
                        lineColor: _embedded
                            ? _embeddedTheme.lineColor
                            : const Color(0xFF111111),
                        avgColor: _embedded
                            ? const Color(0xFFFFA31E)
                            : const Color(0xFFF59E0B),
                        showAverage: _enabled(_ChartOption.average),
                        grouped: grouped,
                        focusY: _embedded && index != null ? _focusY : null,
                        referencePrice: base,
                        showPercentages: fiveDay || !_roundedIntradayChange,
                        axisMode: mode,
                        focusIndex: index,
                      ),
                    )),
                    if (_showVolume)
                      ..._studyPanes(
                        size,
                        fiveDay,
                        data,
                        index,
                        grid,
                        fonts,
                        CustomPaint(
                          painter: _IntradayVolumePainter(
                            strings: _tr,
                            embedded: _embedded,
                            regularCloseMinute: regularClose,
                            isTurnover: _isHkIndex,
                            grouped: grouped,
                            inline: inline,
                            closingTotal: _hkClosingInterval?.total,
                            fontFamilyFallback: fonts,
                            market: _market,
                            points: data,
                            gridColor: grid,
                            upColor:
                                _embedded ? _lineRise : _chartTheme.bullColor,
                            downColor: _embedded
                                ? _askGreen
                                : fiveDay
                                    ? const Color(0xFF22A06B)
                                    : _chartTheme.bearColor,
                            axisMode: mode,
                            focusIndex: index,
                          ),
                          child: inline
                              ? _volumeLegend(
                                  selected,
                                  data.last.time,
                                  fiveDay,
                                  _minuteBarColor(data, slot, _market, grouped,
                                      _lineRise, _askGreen, _flatVolume))
                              : _embedded && !fiveDay && data.isNotEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          4, 4, 54, 0),
                                      child: Align(
                                          alignment: Alignment.topLeft,
                                          child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: _studyButton(
                                                  _MinuteStudy.volume))),
                                    )
                                  : null,
                        ),
                      ),
                  ]),
            ),
          ),
        ),
      );
    });
  }

  List<Widget> _studyPanes(Size size, bool fiveDay, List<LinePoint> data,
      int? index, Color grid, List<String>? fonts, Widget volume) {
    final height =
        _volumeHeight(size.height, fiveDay ? (_embedded ? 109 / 380 : .2) : .3);
    if (!_embedded || fiveDay || data.isEmpty) {
      return [SizedBox(height: height, child: volume)];
    }
    final split = _twoStudies && size.height >= 224;
    return [
      for (final study in [_firstStudy, if (split) _otherStudy(_firstStudy)])
        SizedBox(
            height: split ? size.height * .225 : height,
            child: _minutePane(study, volume, data, index, grid, fonts)),
    ];
  }

  bool get _lotReadout =>
      _market == TencentMarket.mainland || _market == TencentMarket.beijing;

  Widget _volumeLegend(
      TencentMinutePoint point, DateTime time, bool fiveDay, Color volumeInk) {
    final batch = _currentTrades;
    final trade = batch?.trades.firstOrNull;
    final showTrade = trade != null &&
        DateUtils.isSameDay(time, batch?.date) &&
        trade.time.startsWith(_formatClock(time.hour * 60 + time.minute));
    final text = _formatPanelVolume(point.volume!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 54, 0),
      child: Align(
        alignment: Alignment.topLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DefaultTextStyle.merge(
            style: const TextStyle(
                color: _marketLabel,
                fontSize: 12,
                height: 1.15,
                letterSpacing: 0,
                fontWeight: FontWeight.w500),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (!fiveDay) ...[
                _studyButton(_MinuteStudy.volume),
                const SizedBox(width: 6),
                Tooltip(
                  triggerMode: TooltipTriggerMode.tap,
                  message: _lotReadout
                      ? _tr('量为所选分钟的成交手数，现手为最新一笔的成交手数。')
                      : _tr('量为所选分钟的成交股数。'),
                  child: const Icon(Icons.help_outline,
                      size: 14, color: Color(0xFF969696)),
                ),
                const SizedBox(width: 6),
              ],
              ColoredBox(
                color: const Color(0xCEFFFFFF),
                child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: _tr(point.volumeCorrected ? '修订后量: ' : '量: ')),
                      TextSpan(
                          text: _tr.ltrValue(text),
                          style: TextStyle(color: volumeInk)),
                      if (!_lotReadout) TextSpan(text: _tr.unitSuffix('股')),
                      if (showTrade && _lotReadout) ...[
                        TextSpan(text: _tr('   现手: ')),
                        TextSpan(
                          text: trade.isBelowOneLot
                              ? _tr('<1手')
                              : _tr.ltrValue(_formatPanelVolume(trade.volume)),
                          style: TextStyle(color: _tradeStyle(trade.side).$2),
                        ),
                      ],
                    ]),
                    textDirection: _tr.direction),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildKCompositeChart(_Feed period) {
    final original = _candles(period);
    final first = original.firstOrNull;
    final data = period == _Feed.day ? original : _displayCandles(original);
    final references =
        period == _Feed.day ? _dailyReferenceNotes : const <DateTime, String>{};
    final daily = <DateTime, TencentCandle>{
      if (period != _Feed.day)
        for (final day in _dayCandles.whereType<TencentCandle>()) day.time: day,
    };
    final decimals = _priceDecimals;
    final resets = _candleEvents[period]?.indices ?? const <int>{};
    final zeroIsMissing = first is TencentCandle && !first.isAdjusted;
    final waiting = _needsActionHistory(period);
    final (dif, dea) = waiting
        ? const (<double?>[], <double?>[])
        : _calculateMacdLines(data, resets, zeroIsMissing);
    return CandlestickChartWithPanes(
      key: ValueKey((period.name, _symbol)),
      locale: widget.locale,
      embedded: _embedded,
      periodLabel: switch (period) {
        _Feed.day => '日线',
        _Feed.week => '周线',
        _Feed.month => '月线',
        _ => null,
      },
      zeroIsMissing: zeroIsMissing,
      priceDecimals: decimals,
      priceBasis:
          first is TencentCandle ? (first.isAdjusted ? '前复权' : '未复权') : null,
      showVolume: _showVolume,
      volumeLabel: _isHkIndex ? '成交额' : '成交量',
      volumeUnit: _candleVolumeUnit,
      candleDecimals: [
        for (final candle in original)
          candle is TencentCandle ? candle.priceDecimals : decimals,
      ],
      closeDecimals: [
        for (final candle in data)
          candle is TencentCandle ? candle.closeDecimals : decimals,
      ],
      closeNotes: [
        for (final candle in data)
          if (references[candle.time] case final reference?)
            [
              reference,
              if (_closeNote(candle, null, decimals) case final note?) note,
            ].join(' · ')
          else
            _closeNote(candle, daily[candle.time], decimals),
      ],
      resetIndices: resets,
      data: data,
      theme: _embedded ? _embeddedTheme : _chartTheme,
      firstIndicator: dif,
      secondIndicator: dea,
      indicatorStatus: waiting
          ? (_olderSplits.failed ? _tr('历史股本变动未核实') : _tr('正在核对历史股本变动'))
          : null,
      indicatorLabel:
          waiting ? _tr('均线和 MACD 暂不显示') : 'MACD 12/26/9 · DIF / DEA',
    );
  }

  // K-line counters are unscaled. STAR reports shares directly, unlike
  // other mainland instruments. Intraday points already convert to lots.
  String get _candleVolumeUnit => switch (_market) {
        TencentMarket.hongKong when _isHkIndex => '港元',
        TencentMarket.mainland
            when _symbol.startsWith('sh688') || _symbol.startsWith('sh689') =>
          '股',
        TencentMarket.mainland || TencentMarket.beijing => '手',
        _ => '股',
      };

  Widget _intradayLegend(
      List<LinePoint> data, double? previousClose, int? index,
      {bool fiveDay = false}) {
    final selected = index != null && index >= 0 && index < data.length;
    final point = selected ? data[index] : data.lastOrNull;
    final quote = point is TencentMinutePoint ? point : null;
    final decimals = max(_priceDecimals, quote?.priceDecimals ?? 0);
    final price = point != null && _hasPrice(point) ? point.value : null;
    final average = quote?.averagePrice?.toStringAsFixed(decimals);
    final additionalAverage = !fiveDay &&
        widget.supplementBeijingAverage &&
        _market == TencentMarket.beijing &&
        average != null &&
        quote?.cumulativeTurnover == null;
    final averageLabel = _tr(additionalAverage ? '东财均价' : '均价');
    final label =
        _tr(quote?.isReference == true ? '参考' : (selected ? '数值' : '最新'));
    final color = price == null
        ? _marketLabel
        : previousClose == null || price == previousClose
            ? _marketInk
            : price > previousClose
                ? _lineRise
                : _askGreen;
    String? change;
    String? percent;
    if (price != null &&
        previousClose != null &&
        previousClose > 0 &&
        quote?.isReference != true &&
        (fiveDay || !_roundedIntradayChange)) {
      final difference = price - previousClose;
      final rate = difference / previousClose * 100;
      final amount = difference.toStringAsFixed(decimals);
      if (difference == 0 || double.parse(amount) != 0) {
        change = amount;
        percent = '${rate.toStringAsFixed(_percentDigits(rate))}%';
      }
    }
    final showAverage = _enabled(_ChartOption.average) &&
        !isTencentMainlandIndex(_symbol) &&
        !isTencentOverseasIndex(_symbol);
    final priceText = price?.toStringAsFixed(decimals) ?? '—';
    const style = TextStyle(
        fontSize: 12,
        letterSpacing: -.06,
        fontWeight: FontWeight.w500,
        height: 1.1);
    const avgStyle = TextStyle(color: Color(0xFFFCB00A));
    final priceStyle = TextStyle(color: fiveDay ? Colors.black : color);
    final changeStyle = TextStyle(color: color);

    // Give each number its own LTR run so bidi reordering cannot detach
    // the percent sign or move a minus sign onto the adjacent price.
    Widget rtlLegend() {
      Widget value(String text, TextStyle ink) =>
          Text(text, textDirection: TextDirection.ltr, style: style.merge(ink));
      Widget caption(String text, TextStyle ink) => Text('$text: ',
          textDirection: TextDirection.rtl, style: style.merge(ink));
      return Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.rtl,
          children: [
            if (showAverage) ...[
              caption(averageLabel, avgStyle),
              value(average ?? '—', avgStyle),
              const SizedBox(width: 7),
            ],
            caption(label, priceStyle),
            value(priceText, priceStyle),
            for (final reading in [change, percent])
              if (reading != null) ...[
                const SizedBox(width: 7),
                value(reading, changeStyle),
              ],
          ]);
    }

    return SizedBox(
      height: 20,
      child: Align(
        alignment: const Alignment(-1, -.2),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: _tr.direction == TextDirection.rtl
              ? rtlLegend()
              : Text.rich(
                  TextSpan(children: [
                    if (showAverage)
                      TextSpan(
                          text: '$averageLabel: ${average ?? '—'}  ',
                          style: avgStyle),
                    TextSpan(text: '$label: $priceText', style: priceStyle),
                    if (change != null)
                      TextSpan(text: '  $change  $percent', style: changeStyle),
                  ]),
                  style: style,
                ),
        ),
      ),
    );
  }

  Widget _buildIntradayReferenceChart(List<LinePoint> data) {
    final session = _session;
    final book =
        _belongsToSession(_orderBook?.quoteTime, session) ? _orderBook : null;
    final batch = _currentTrades;
    final referencePrice = book?.previousClose;
    final orderRows = _OrderLevelRow.fromBook(book,
        fixedDepth:
            _embedded && _lotReadout && !isTencentMainlandIndex(_symbol));
    final details = _tradeDetailsBatch ?? batch;
    if (_wide.isShowing && _lotReadout) {
      return _wideIntraday(data, orderRows, referencePrice);
    }

    return Padding(
      padding: _embedded
          ? const EdgeInsets.fromLTRB(3.5, 0, 3.5, 8.5)
          : const EdgeInsets.fromLTRB(12, 2, 12, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Column(
            children: [
              if (_embedded && constraints.maxHeight >= 100)
                _intradayLegend(data, referencePrice, _intradayFocusIndex),
              if (_embedded &&
                  constraints.maxHeight >= 130 &&
                  _belongsToSession(_snapshot?.time, session))
                if (_snapshot?.fundValue case final fund?)
                  SizedBox(
                      height: 19,
                      child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text.rich(
                                  TextSpan(children: [
                                    TextSpan(
                                        text: _tr('实时参考净值(IOPV): {0} ',
                                            [fund.iopv.toStringAsFixed(4)]),
                                        style: const TextStyle(
                                            color: Color(0xff9901fd))),
                                    TextSpan(
                                        text: _tr('溢价率: {0}%',
                                            [fund.premium.toStringAsFixed(2)]),
                                        style: TextStyle(
                                            color: fund.premium > 0
                                                ? _lineRise
                                                : fund.premium < 0
                                                    ? _askGreen
                                                    : _marketInk)),
                                  ]),
                                  style: const TextStyle(fontSize: 12))))),
              Expanded(
                child: Container(
                  // In embedded mode each plot draws its own hairline frame.
                  // A second border here would darken the grid and shift both
                  // the time axis and the last-price line down a point.
                  decoration: _embedded
                      ? null
                      : BoxDecoration(
                          color: const Color(0xFFF7F7F7),
                          border: Border.all(color: _chartTheme.gridColor),
                        ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final rightWidth = _embedded
                          ? min(constraints.maxWidth * 0.30, 240.0)
                          : mathMin(
                              (constraints.maxWidth * 0.285)
                                  .clamp(132.0, 240.0),
                              constraints.maxWidth * 0.45,
                            );
                      return Row(
                        children: [
                          Expanded(
                              child: _plotControls(
                                  _linePlot(data, referencePrice),
                                  depth: _showRightPanel)),
                          if (_showRightPanel &&
                              _enabled(_ChartOption.depth)) ...[
                            Container(
                                width: _embedded ? .5 : 1,
                                color: _embedded
                                    ? _embeddedTheme.gridColor
                                    : const Color(0xFFDADADA)),
                            SizedBox(
                              width: rightWidth,
                              child: Container(
                                color: _embedded
                                    ? Colors.white
                                    : const Color(0xFFFAFAFA),
                                foregroundDecoration: _embedded
                                    ? BoxDecoration(
                                        border: Border.all(
                                            width: .5,
                                            color: _embeddedTheme.gridColor))
                                    : null,
                                child: _buildIntradayRightPanel(
                                  orderBook: orderRows,
                                  trades: batch?.trades ?? const [],
                                  referencePrice: referencePrice,
                                  detailsTrades: details?.trades ?? const [],
                                  detailsDate: details?.date,
                                  isLoadingDetails: _isLoadingTradeDetails,
                                  hasMoreDetails: _hasMoreTradeDetails,
                                  detailsLoadFailed: _tradeDetailsLoadFailed,
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Color _priceColor(double price, double? referencePrice) {
    if (referencePrice == null || (price - referencePrice).abs() < 1e-8) {
      return const Color(0xFF6B7785);
    }
    return price > referencePrice
        ? const Color(0xFFE53935)
        : const Color(0xFF22A06B);
  }

  void _setIntradayRightTab(int value) {
    setState(() => _intradayRightTab = value);
  }
}

Future<T?> _tryQuote<T>(Future<T> request) async {
  try {
    return await request;
  } catch (_) {
    return null;
  }
}

(List<double?>, List<double?>) _calculateMacdLines(
    List<CandleData> data, Set<int> resets, bool zeroIsMissing) {
  final dif = <double?>[];
  final dea = <double?>[];
  var fastEma = 0.0;
  var slowEma = 0.0;
  var signalEma = 0.0;
  var restart = true;
  for (var i = 0; i < data.length; i++) {
    final candle = data[i];
    if (zeroIsMissing && candle.close == 0) {
      dif.add(null);
      dea.add(null);
      restart = true;
      continue;
    }
    if (restart || resets.contains(i)) {
      fastEma = slowEma = candle.close;
      signalEma = 0;
      restart = false;
    }
    fastEma += (candle.close - fastEma) * (2 / 13);
    slowEma += (candle.close - slowEma) * (2 / 27);
    final difference = fastEma - slowEma;
    signalEma += (difference - signalEma) * (2 / 10);
    dif.add(difference);
    dea.add(signalEma);
  }
  return (dif, dea);
}

String _dateLabel(DateTime time) => time.toIso8601String().substring(0, 10);

bool _belongsToSession(DateTime? quoteDate, DateTime? session) =>
    quoteDate == null ||
    session == null ||
    DateUtils.isSameDay(quoteDate, session);

class _OrderLevelRow {
  const _OrderLevelRow(this.isBid, this.level, this.quote);

  static List<_OrderLevelRow> fromBook(TencentOrderBook? book,
      {required bool fixedDepth}) {
    if (book == null || (book.buys.isEmpty && book.sells.isEmpty)) {
      return const [];
    }
    if (!fixedDepth) {
      return [
        for (final ask in book.sells.reversed)
          _OrderLevelRow(false, ask.level, ask),
        for (final bid in book.buys) _OrderLevelRow(true, bid.level, bid),
      ];
    }
    // Keep the spread in the middle even at a price limit. Levels are
    // exchange ranks, so a gap in price ticks does not imply a missing rank.
    final asks = {for (final ask in book.sells) ask.level: ask};
    final bids = {for (final bid in book.buys) bid.level: bid};
    return [
      for (int i = 5; i >= 1; i--) _OrderLevelRow(false, i, asks[i]),
      for (int i = 1; i <= 5; i++) _OrderLevelRow(true, i, bids[i]),
    ];
  }

  final bool isBid;
  final int level;
  String label(ChartStrings tr) => tr(isBid ? '买{0}' : '卖{0}', [level]);

  final TencentOrderLevel? quote;
  String get priceText => quote?.priceText ?? '--';
}

/// Price, volume and pointer hit testing must use the same trading clock.
class _LineAxis {
  _LineAxis(List<LinePoint> points, _TimeAxisMode mode,
      {required TencentMarket market}) {
    // Tencent supplies wall-clock times in the market's own time zone.
    openMinute = market == TencentMarket.uk ? 8 * 60 : 9 * 60 + 30;
    if (mode == _TimeAxisMode.multiDay && points.isNotEmpty) {
      // Each day has its own clock, even when a five-day chart spans both
      // ordinary and half sessions. Reserve equally wide date columns.
      final sessions = <_LineAxis>[];
      var stride = 0;
      for (var start = 0; start < points.length;) {
        final t = points[start].time;
        var end = start + 1;
        while (
            end < points.length && DateUtils.isSameDay(points[end].time, t)) {
          end++;
        }
        final day = _LineAxis(
            points.sublist(start, end), _TimeAxisMode.intraday,
            market: market);
        sessions.add(day);
        stride = max(stride, day.totalSlots + 1);
        days.add(t.year * 10000 + t.month * 100 + t.day);
        start = end;
      }
      for (final (index, day) in sessions.indexed) {
        final duration = day.totalSlots + 1;
        for (final slot in day.slots) {
          slots.add(index * stride + (slot * stride / duration).round());
        }
      }
      segments = max(5, days.length);
      totalSlots = segments * stride;
      middleSlot = totalSlots ~/ 2;
      closeMinute = points.last.time.hour * 60 + points.last.time.minute;
      return;
    }
    final continuous = market.usesUsMinute;
    final hongKong = market == TencentMarket.hongKong;
    final date = points.firstOrNull?.time;
    final scheduled =
        date == null ? null : exchangeCloseMinute(market.name, date);
    const reopen = 13 * 60;
    final morningSlots = hongKong ? 150 : 120;
    var lastMorning = openMinute + morningSlots;
    // Preserve any reported extended morning or half-day auction points.
    if (hongKong) {
      for (final point in points) {
        final minute = point.time.hour * 60 + point.time.minute;
        if (minute > lastMorning && minute < reopen) lastMorning = minute;
      }
    }
    // The last morning point and the 13:00 reopening have different prices
    // and volumes. Compress the lunch break without merging those points.
    final afternoonSlot = lastMorning - openMinute + 1;
    final shortHk =
        hongKong && scheduled == 720 && points.every((p) => p.time.hour < 13);
    var lastSlot = switch (market) {
      TencentMarket.us => (scheduled ?? 960) - openMinute,
      TencentMarket.uk => (scheduled ?? 990) - openMinute,
      TencentMarket.hongKong when shortHk => lastMorning - openMinute,
      TencentMarket.hongKong => afternoonSlot + 180,
      TencentMarket.mainland
          when points.firstOrNull is TencentMinutePoint &&
              (points.first as TencentMinutePoint).lateBondClose =>
        afternoonSlot + 150,
      _ => _intradayTotalSlots + 1,
    };
    for (final point in points) {
      final minute = point.time.hour * 60 + point.time.minute;
      final int slot;
      if (!continuous && minute >= reopen) {
        slot = afternoonSlot + minute - reopen;
      } else {
        final end = continuous ? 24 * 60 : lastMorning;
        slot = minute.clamp(openMinute, end) - openMinute;
      }
      slots.add(slot);
      // A late HK index update can follow the auction by several hours.
      // Retain the timestamp without joining across unreported minutes.
      if (slot > lastSlot) lastSlot = slot;
    }
    closeMinute = continuous || shortHk
        ? openMinute + lastSlot
        : reopen + lastSlot - afternoonSlot;
    middleSlot = continuous || shortHk ? lastSlot ~/ 2 : morningSlots;
    segments = 4;
    totalSlots = lastSlot;
  }

  final slots = <int>[];
  final days = <int>[];
  bool get spansYears =>
      days.isNotEmpty && days.first ~/ 10000 != days.last ~/ 10000;
  late final int openMinute;
  late final int middleSlot;
  late final int closeMinute;
  late final int segments;
  late final int totalSlots;
}

double _lineInset(bool embedded) => embedded ? 0 : 7;

int? _nearestLinePointIndex(
  double localDx,
  double chartWidth,
  List<LinePoint> points, {
  required _TimeAxisMode mode,
  required bool embedded,
  required TencentMarket market,
}) {
  if (points.isEmpty) return null;
  final leftPad = _lineInset(embedded);
  final usableWidth = mathMax(1.0, chartWidth - 2 * leftPad);
  final axis = _LineAxis(points, mode, market: market);
  final target =
      ((localDx - leftPad) / usableWidth).clamp(0.0, 1.0) * axis.totalSlots;
  final slots = axis.slots;
  // The five-day view reserves whole columns for absent sessions. Never
  // select an adjacent day, even if its close is closer than today's open.
  var begin = 0;
  var end = axis.totalSlots + 1;
  if (mode == _TimeAxisMode.multiDay) {
    final stride = axis.totalSlots ~/ axis.segments;
    final day = (target ~/ stride).clamp(0, axis.segments - 1);
    if (day >= axis.days.length) return null;
    begin = day * stride;
    end = begin + stride;
  }
  int? idx;
  var best = double.infinity;
  for (var i = 0; i < slots.length; i++) {
    if (slots[i] < begin) continue;
    if (slots[i] >= end) break;
    final delta = (slots[i] - target).abs();
    if (delta < best) {
      best = delta;
      idx = i;
    }
  }
  return idx;
}

String _formatMonthDay(int dayKey) {
  final m = ((dayKey ~/ 100) % 100).toString().padLeft(2, '0');
  final d = (dayKey % 100).toString().padLeft(2, '0');
  return '$m/$d';
}

List<LinePoint> _pickLatestDayLine(List<LinePoint> points) {
  final last = points.last.time;
  final first = points.indexWhere((p) => DateUtils.isSameDay(p.time, last));
  return points.sublist(first);
}

class _KeepChartAlive extends StatefulWidget {
  const _KeepChartAlive({required this.child});

  final Widget child;

  @override
  State<_KeepChartAlive> createState() => _KeepChartAliveState();
}

class _KeepChartAliveState extends State<_KeepChartAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

double mathMax(double a, double b) => a > b ? a : b;
double mathMin(double a, double b) => a < b ? a : b;
