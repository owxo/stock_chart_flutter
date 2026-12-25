import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

import 'quote_fundamentals.dart';
import 'symbol_location_stub.dart'
    if (dart.library.js_interop) 'symbol_location_web.dart';

void main() {
  final params = Uri.base.queryParameters;
  runApp(ExampleApp(
      embedded: params['embedded'] == '1',
      showQuoteHeader:
          const {'1', 'true'}.contains(params['showQuoteHeader'])));
}

class ExampleApp extends StatefulWidget {
  const ExampleApp(
      {super.key,
      this.initialSymbol,
      this.embedded = false,
      this.showQuoteHeader = false});

  final String? initialSymbol;
  final bool embedded;
  final bool showQuoteHeader;

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  final TextEditingController _symbolController = TextEditingController();
  String _symbol = '';
  String? _symbolError;
  int _refreshToken = 0;

  @override
  void initState() {
    super.initState();
    _symbolController.text =
        widget.initialSymbol ?? Uri.base.queryParameters['symbol'] ?? '';
    _applySymbol();
  }

  @override
  void dispose() {
    _symbolController.dispose();
    super.dispose();
  }

  void _loadSymbol() {
    setState(() {
      _applySymbol();
      _refreshToken++;
    });
    if (_symbol.isEmpty && _symbolError == null) replaceSymbol('');
  }

  void _applySymbol() {
    final input = _symbolController.text.trim();
    final symbol = TencentStockChartPage.normalizeSymbol(input);
    _symbol = symbol;
    _symbolError = symbol.isEmpty && input.isNotEmpty
        ? '请输入有效代码，如 600519 或 hk00700'
        : null;
    if (_symbolError == null) {
      _symbolController.value = TextEditingValue(
        text: symbol,
        selection: TextSelection.collapsed(offset: symbol.length),
      );
    }
  }

  void _clearSymbol() {
    setState(() {
      _symbol = '';
      _symbolError = null;
      _symbolController.clear();
    });
    replaceSymbol('');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        // The manifest font is ready before the first frame, including
        // common Chinese characters in names returned by the quote feed.
        fontFamilyFallback: kIsWeb ? const ['ChartChinese'] : null,
        scaffoldBackgroundColor: const Color(0xFFF7F9FC),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F6FFF),
          brightness: Brightness.light,
        ),
      ),
      home: widget.embedded
          ? Scaffold(
              body: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: TencentStockChartPage.embedded(
                    symbol: _symbol,
                    showQuoteHeader: widget.showQuoteHeader,
                    loadQuoteFundamentals: fetchQuoteFundamentals,
                    onSymbolLoaded: replaceSymbol,
                  ),
                ),
              ),
            )
          : _buildSearchPage(),
    );
  }

  Widget _buildSearchPage() {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _SymbolInputBar(
              controller: _symbolController,
              activeSymbol: _symbol,
              errorText: _symbolError,
              onChanged: _symbolError == null
                  ? null
                  : (_) => setState(() => _symbolError = null),
              onLoad: _loadSymbol,
              onClear: _clearSymbol,
            ),
            Expanded(
              child: TencentStockChartPage(
                symbol: _symbol,
                showQuoteHeader: widget.showQuoteHeader,
                loadQuoteFundamentals: fetchQuoteFundamentals,
                onSymbolLoaded: replaceSymbol,
                refreshToken: _refreshToken,
                autoRefreshSeconds: 3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SymbolInputBar extends StatelessWidget {
  const _SymbolInputBar({
    required this.controller,
    required this.activeSymbol,
    required this.errorText,
    required this.onChanged,
    required this.onLoad,
    required this.onClear,
  });

  final TextEditingController controller;
  final String activeSymbol;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final VoidCallback onLoad;
  final VoidCallback onClear;

  Future<void> _chooseSymbol(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final symbol = await showDialog<String>(
      context: context,
      builder: (_) => const _MarketExamples(),
    );
    if (symbol == null || !context.mounted) return;
    controller.text = symbol;
    onLoad();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => _buildBar(context, value.text),
    );
  }

  Widget _buildBar(BuildContext context, String input) {
    final pending = activeSymbol.isNotEmpty &&
        TencentStockChartPage.normalizeSymbol(input) != activeSymbol;
    final canClear =
        activeSymbol.isNotEmpty || errorText != null || input.isNotEmpty;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            onPressed: () => _chooseSymbol(context),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('市场'),
                Icon(Icons.expand_more_rounded, size: 20),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: onChanged,
              onSubmitted: (_) => onLoad(),
              decoration: InputDecoration(
                isDense: true,
                // Keep the current chart identifiable even after the field
                // loses focus or the draft is erased without submitting it.
                floatingLabelBehavior: FloatingLabelBehavior.always,
                label: pending
                    ? Semantics(
                        liveRegion: true,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '当前行情 $activeSymbol',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : null,
                hintText: '股票代码',
                errorText: errorText,
                errorMaxLines: 2,
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(6)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: '加载行情',
            onPressed: () {
              FocusScope.of(context).unfocus();
              onLoad();
            },
            icon: const Icon(Icons.search_rounded),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '清空代码',
            onPressed: canClear ? onClear : null,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _MarketExamples extends StatelessWidget {
  const _MarketExamples();

  static const _examples = [
    ('沪市', '贵州茅台', 'sh600519'),
    ('深市', '平安银行', 'sz000001'),
    ('北交所', '锦波生物', 'bj920982'),
    ('港股', '腾讯控股', 'hk00700'),
    ('港股指数', '恒生指数', 'hkHSI'),
    ('港股指数', '恒生科技指数', 'hkHSTECH'),
    ('港股指数', '国企指数', 'hkHSCEI'),
    ('港股指数', '红筹指数', 'hkHSCCI'),
    ('港股指数', '恒生金融分类指数', 'hkHSF'),
    ('港股指数', '恒生公用事业分类指数', 'hkHSU'),
    ('港股指数', '恒生地产分类指数', 'hkHSP'),
    ('港股指数', '恒生工商分类指数', 'hkHSC'),
    ('港股指数', '恒指波动率指数', 'hkVHSI'),
    ('美股', '苹果', 'usAAPL.OQ'),
    ('美股', '可口可乐', 'usKO.N'),
    ('美股指数', '道琼斯', 'usDJI'),
    ('美股指数', '标普500', 'usINX'),
    ('美股指数', '纳斯达克综合', 'usIXIC'),
    ('美股指数', '纳斯达克100', 'usNDX'),
    ('美股指数', '纳斯达克生物科技', 'usNBI'),
    ('英股', '汇丰控股', 'ukHSBA'),
    ('英股', '英国石油公司', 'ukBP.'),
    ('英股', '劳斯莱斯', 'ukRR.'),
    ('英国指数', '富时100', 'ukUKX'),
    ('英国指数', '富时250', 'ukMCX'),
    ('英国指数', '富时AIM全股', 'ukAXX'),
    ('日股', '丰田汽车', 'jp7203'),
    ('韩股', '三星电子', 'kr005930'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SimpleDialog(
      insetPadding: const EdgeInsets.all(14),
      titlePadding: const EdgeInsets.fromLTRB(18, 8, 8, 0),
      title: Row(
        children: [
          const Expanded(child: Text('市场示例', style: TextStyle(fontSize: 18))),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.only(bottom: 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: SizedBox(
            width: 300,
            child: Text(
              '点选示例查看行情。沪深北可直接输入六位代码，其他市场请带前缀。美股也可简写为 usAAPL。',
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ),
        ),
        const Divider(height: 1),
        for (final (market, name, symbol) in _examples)
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            onPressed: () => Navigator.pop(context, symbol),
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  SizedBox(
                    width: 58,
                    child:
                        Text(market, style: TextStyle(color: colors.primary)),
                  ),
                  Expanded(child: Text(name)),
                  Text(symbol,
                      style: TextStyle(color: colors.onSurfaceVariant)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
